@preconcurrency import AppKit
import CoreGraphics
import HankAX
import HankBuiltins
import HankKernel
import HankStore
import HankWindowing

@MainActor
final class Phase3CommandExecutor: CommandExecutor {
  private let accessibility: AccessibilityService
  private let repository: GRDBUsageRepository
  private let selectionService: SelectionService
  private let targetApplication: @MainActor () -> NSRunningApplication?
  private let openWindowSettings: @MainActor () -> Void
  private let layoutsChanged: @MainActor () async -> Void

  init(
    accessibility: AccessibilityService,
    repository: GRDBUsageRepository,
    selectionService: SelectionService,
    targetApplication: @escaping @MainActor () -> NSRunningApplication?,
    openWindowSettings: @escaping @MainActor () -> Void,
    layoutsChanged: @escaping @MainActor () async -> Void
  ) {
    self.accessibility = accessibility
    self.repository = repository
    self.selectionService = selectionService
    self.targetApplication = targetApplication
    self.openWindowSettings = openWindowSettings
    self.layoutsChanged = layoutsChanged
  }

  func execute(
    action: CommandActionDescriptor,
    for command: CommandDescriptor
  ) async throws -> CommandExecutionResult {
    switch action.id {
    case WindowActionID.perform:
      return try await performWindowCommand(command)
    case WindowLayoutActionID.apply:
      return try await applyLayout(command)
    case WindowLayoutActionID.edit:
      openWindowSettings()
      return .dismiss
    case WindowLayoutActionID.delete:
      return try await deleteLayout(command)
    case MenuActionID.press:
      guard case .menuItem(let metadata) = command.kind else {
        throw CommandExecutionError.unsupportedAction(action.id)
      }
      targetApplication()?.activate()
      try await Task.sleep(for: .milliseconds(35))
      try await accessibility.pressMenuItem(
        sessionToken: metadata.sessionToken,
        targetProcessIdentifier: metadata.targetProcessIdentifier
      )
      return .dismiss
    case SelectionActionID.copy:
      let capture = try await selectionService.capture(from: targetApplication())
      let pasteboard = NSPasteboard.general
      pasteboard.clearContents()
      guard pasteboard.setString(capture.text, forType: .string) else {
        throw CommandExecutionError.actionFailed("The selected text could not be copied.")
      }
      return .dismiss
    default:
      throw CommandExecutionError.unsupportedAction(action.id)
    }
  }

  private func performWindowCommand(_ command: CommandDescriptor) async throws
    -> CommandExecutionResult
  {
    guard case .window(let metadata) = command.kind,
      let operation = WindowOperation(rawValue: metadata.operation)
    else { throw CommandExecutionError.actionFailed("This window command is malformed.") }
    if operation == .nextDesktop || operation == .previousDesktop {
      postDesktopSwitch(next: operation == .nextDesktop)
      return .dismiss
    }
    let signpost = HankSignposts.begin("AXWindowAction")
    defer { HankSignposts.end("AXWindowAction", id: signpost) }
    let target = try currentTarget()
    _ = try await accessibility.performWindowOperation(
      operation,
      target: target,
      screens: currentScreens()
    )
    return .dismiss
  }

  private func applyLayout(_ command: CommandDescriptor) async throws -> CommandExecutionResult {
    guard case .windowLayout(let metadata) = command.kind,
      let layout = try await repository.windowLayouts().first(where: { $0.id == metadata.layoutID })
    else { throw CommandExecutionError.actionFailed("That window layout no longer exists.") }
    guard !layout.slots.isEmpty, layout.slots.allSatisfy(\.frame.isValid) else {
      throw CommandExecutionError.actionFailed("The layout has no valid regions.")
    }
    let capturedTarget = try currentTarget()
    let screens = currentScreens()
    let targetWindows = await accessibility.windows(targets: [capturedTarget], screens: screens)
    let fallbackScreen = targetWindows.first(where: \.isFocused)?.screenIdentifier
      ?? targetWindows.first?.screenIdentifier

    var skipped: [String] = []
    var placements: [WindowPlacement] = []
    if !layout.isMultiWindow {
      guard let slot = layout.slots.first,
        let window = targetWindows.first(where: \.isFocused)
          ?? targetWindows.first(where: \.isMain)
          ?? targetWindows.first
      else { throw AXFailure.noFocusedWindow }
      placements = [
        WindowPlacement(
          windowToken: window.sessionToken,
          normalizedFrame: slot.frame,
          screen: slot.displayIdentifier.map(ScreenTarget.persistentIdentifier)
            ?? .targetDisplay
        )
      ]
    } else {
      let bundleIdentifiers = Set(layout.slots.compactMap(\.bundleIdentifier))
      let applications = NSWorkspace.shared.runningApplications.filter {
        guard let bundleIdentifier = $0.bundleIdentifier else { return false }
        return bundleIdentifiers.contains(bundleIdentifier) && !$0.isTerminated
      }
      let targets = applications.map {
        AXTarget(
          processIdentifier: Int32($0.processIdentifier),
          bundleIdentifier: $0.bundleIdentifier,
          bundleURL: $0.bundleURL
        )
      }
      let windows = await accessibility.windows(targets: targets, screens: screens)
      var used = Set<WindowIdentity>()
      for slot in layout.slots.sorted(by: { $0.sortOrder < $1.sortOrder }) {
        guard let bundleIdentifier = slot.bundleIdentifier, !bundleIdentifier.isEmpty else {
          skipped.append("A multi-window slot has no application assigned.")
          continue
        }
        let match = windows.first {
          $0.target.bundleIdentifier == bundleIdentifier
            && !used.contains($0.id)
            && WindowTitleMatcher.matches($0.title, pattern: slot.titlePattern)
        }
        guard let match else {
          let appName = NSWorkspace.shared.urlForApplication(
            withBundleIdentifier: bundleIdentifier
          )?.deletingPathExtension().lastPathComponent ?? bundleIdentifier
          skipped.append("No matching window is open for \(appName).")
          continue
        }
        used.insert(match.id)
        placements.append(
          WindowPlacement(
            windowToken: match.sessionToken,
            normalizedFrame: slot.frame,
            screen: slot.displayIdentifier.map(ScreenTarget.persistentIdentifier)
              ?? .targetDisplay
          ))
      }
    }
    let report = await accessibility.applyPlacements(
      placements,
      screens: screens,
      fallbackScreenIdentifier: fallbackScreen
    )
    let details = skipped + report.skippedReasons
    if details.isEmpty {
      return .dismiss
    }
    return .report(
      CommandExecutionReport(
        title: "Moved \(report.movedWindowCount) window\(report.movedWindowCount == 1 ? "" : "s")",
        details: details,
        disposition: .keepOpen
      ))
  }

  private func deleteLayout(_ command: CommandDescriptor) async throws -> CommandExecutionResult {
    guard case .windowLayout(let metadata) = command.kind else {
      throw CommandExecutionError.unsupportedAction(WindowLayoutActionID.delete)
    }
    let alert = NSAlert()
    alert.alertStyle = .warning
    alert.messageText = "Delete “\(command.title)”?"
    alert.informativeText = "Its alias and global hotkey will also be removed."
    alert.addButton(withTitle: "Delete")
    alert.addButton(withTitle: "Cancel")
    guard alert.runModal() == .alertFirstButtonReturn else { return .keepOpen }
    try await repository.deleteWindowLayout(id: metadata.layoutID)
    await layoutsChanged()
    return .refresh
  }

  private func currentTarget() throws -> AXTarget {
    guard let application = targetApplication(), !application.isTerminated else {
      throw AXFailure.targetUnavailable
    }
    return AXTarget(
      processIdentifier: Int32(application.processIdentifier),
      bundleIdentifier: application.bundleIdentifier,
      bundleURL: application.bundleURL
    )
  }

  private func currentScreens() -> [ScreenSnapshot] {
    let primaryID = CGMainDisplayID()
    return NSScreen.screens.compactMap { screen in
      guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")]
        as? NSNumber
      else { return nil }
      let displayID = CGDirectDisplayID(number.uint32Value)
      let identifier = CGDisplayCreateUUIDFromDisplayID(displayID)
        .flatMap { CFUUIDCreateString(nil, $0.takeRetainedValue()) as String? }
        ?? "display.\(displayID)"
      return ScreenSnapshot(
        id: displayID,
        persistentIdentifier: identifier,
        frame: WindowFrame(screen.frame),
        visibleFrame: WindowFrame(screen.visibleFrame),
        isPrimary: displayID == primaryID
      )
    }
  }

  private func postDesktopSwitch(next: Bool) {
    guard let source = CGEventSource(stateID: .combinedSessionState),
      let down = CGEvent(
        keyboardEventSource: source,
        virtualKey: next ? 124 : 123,
        keyDown: true
      ),
      let up = CGEvent(
        keyboardEventSource: source,
        virtualKey: next ? 124 : 123,
        keyDown: false
      )
    else { return }
    down.flags = .maskControl
    up.flags = .maskControl
    down.post(tap: .cghidEventTap)
    up.post(tap: .cghidEventTap)
  }
}
