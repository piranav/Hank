import AppKit
import HankBuiltins
import HankKernel
import HankStore
import QuickLookUI

@MainActor
final class ApplicationCommandExecutor: CommandExecutor {
  private let usageRepository: any UsageRepository

  init(usageRepository: any UsageRepository) {
    self.usageRepository = usageRepository
  }

  func execute(
    action: CommandActionDescriptor,
    for command: CommandDescriptor
  ) async throws -> CommandExecutionResult {
    guard case .application(let metadata) = command.kind else {
      throw CommandExecutionError.unsupportedAction(action.id)
    }
    guard FileManager.default.fileExists(atPath: metadata.bundleURL.path) else {
      throw CommandExecutionError.applicationUnavailable(metadata.bundleURL)
    }

    switch action.id {
    case ApplicationActionID.open:
      try await open(metadata, createsNewInstance: false)
      return .dismiss
    case ApplicationActionID.openNew:
      try await open(metadata, createsNewInstance: true)
      return .dismiss
    case ApplicationActionID.reveal:
      NSWorkspace.shared.activateFileViewerSelecting([metadata.bundleURL])
      return .dismiss
    case ApplicationActionID.copyPath:
      NSPasteboard.general.clearContents()
      NSPasteboard.general.setString(metadata.bundleURL.path, forType: .string)
      return .dismiss
    case ApplicationActionID.favorite:
      try await usageRepository.setFavorite(commandID: command.id, isFavorite: true)
      return .refresh
    case ApplicationActionID.unfavorite:
      try await usageRepository.setFavorite(commandID: command.id, isFavorite: false)
      return .refresh
    case ApplicationActionID.quit:
      runningApplication(for: metadata)?.terminate()
      return .refresh
    case ApplicationActionID.forceQuit:
      guard confirmForceQuit(applicationName: command.title) else { return .keepOpen }
      runningApplication(for: metadata)?.forceTerminate()
      return .refresh
    case ApplicationActionID.uninstall:
      guard let selectedPaths = chooseUninstallPaths(metadata: metadata, name: command.title) else {
        return .keepOpen
      }
      for url in selectedPaths {
        do {
          _ = try FileManager.default.trashItem(at: url, resultingItemURL: nil)
        } catch {
          throw CommandExecutionError.actionFailed(
            "Could not move \(url.path) to the Trash: \(error.localizedDescription)"
          )
        }
      }
      return .refresh
    default:
      throw CommandExecutionError.unsupportedAction(action.id)
    }
  }

  private func open(_ metadata: ApplicationMetadata, createsNewInstance: Bool) async throws {
    if !createsNewInstance, let running = runningApplication(for: metadata) {
      running.activate()
      return
    }

    let configuration = NSWorkspace.OpenConfiguration()
    configuration.activates = true
    configuration.createsNewApplicationInstance = createsNewInstance
    _ = try await NSWorkspace.shared.openApplication(
      at: metadata.bundleURL, configuration: configuration)
  }

  private func runningApplication(for metadata: ApplicationMetadata) -> NSRunningApplication? {
    if let bundleIdentifier = metadata.bundleIdentifier {
      return NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier).first
    }
    return NSWorkspace.shared.runningApplications.first { $0.bundleURL == metadata.bundleURL }
  }

  private func confirmForceQuit(applicationName: String) -> Bool {
    let alert = NSAlert()
    alert.alertStyle = .critical
    alert.messageText = "Force Quit \(applicationName)?"
    alert.informativeText = "Unsaved changes in \(applicationName) will be lost."
    alert.addButton(withTitle: "Force Quit")
    alert.addButton(withTitle: "Cancel")
    return alert.runModal() == .alertFirstButtonReturn
  }

  private func chooseUninstallPaths(metadata: ApplicationMetadata, name: String) -> [URL]? {
    let fileManager = FileManager.default
    let home = fileManager.homeDirectoryForCurrentUser
    let bundleID = metadata.bundleIdentifier
    var candidates = [metadata.bundleURL]
    if let bundleID {
      candidates.append(contentsOf: [
        home.appending(path: "Library/Application Support/\(bundleID)"),
        home.appending(path: "Library/Caches/\(bundleID)"),
        home.appending(path: "Library/Preferences/\(bundleID).plist"),
        home.appending(path: "Library/Saved Application State/\(bundleID).savedState"),
      ])
    }
    candidates.append(home.appending(path: "Library/Application Support/\(name)"))
    candidates = Array(Set(candidates.map(\.standardizedFileURL)))
      .filter { fileManager.fileExists(atPath: $0.path) }
      .sorted { $0.path < $1.path }

    let alert = NSAlert()
    alert.alertStyle = .critical
    alert.messageText = "Uninstall \(name)?"
    alert.informativeText =
      "Select each path you want moved to the Trash. Related data is unchecked by default."
    let stack = NSStackView()
    stack.orientation = .vertical
    stack.alignment = .leading
    stack.spacing = 6
    var choices: [(NSButton, URL)] = []
    for (index, url) in candidates.enumerated() {
      let button = NSButton(checkboxWithTitle: url.path, target: nil, action: nil)
      button.state = index == candidates.firstIndex(of: metadata.bundleURL) ? .on : .off
      if url == metadata.bundleURL {
        button.isEnabled = false
      }
      stack.addArrangedSubview(button)
      choices.append((button, url))
    }
    stack.frame = NSRect(x: 0, y: 0, width: 520, height: CGFloat(candidates.count * 27))
    alert.accessoryView = stack
    alert.addButton(withTitle: "Move Selected to Trash")
    alert.addButton(withTitle: "Cancel")
    guard alert.runModal() == .alertFirstButtonReturn else { return nil }
    return choices.filter { $0.0.state == .on }.map(\.1)
  }
}

@MainActor
final class SystemCommandExecutor: CommandExecutor {
  private let openSettings: @MainActor @Sendable () -> Void
  private let quit: @MainActor @Sendable () -> Void

  init(
    openSettings: @escaping @MainActor @Sendable () -> Void,
    quit: @escaping @MainActor @Sendable () -> Void
  ) {
    self.openSettings = openSettings
    self.quit = quit
  }

  func execute(
    action: CommandActionDescriptor,
    for command: CommandDescriptor
  ) async throws -> CommandExecutionResult {
    switch action.id {
    case SystemActionID.openSettings:
      openSettings()
      return .dismiss
    case SystemActionID.quitHank:
      quit()
      return .dismiss
    default:
      throw CommandExecutionError.unsupportedAction(action.id)
    }
  }
}

@MainActor
final class CoreUtilityCommandExecutor: NSObject, CommandExecutor {
  private let repository: GRDBUsageRepository
  private let pasteService: ClipboardPasteService
  private let targetApplication: @MainActor @Sendable () -> NSRunningApplication?
  private var previewURL: URL?

  init(
    repository: GRDBUsageRepository,
    pasteService: ClipboardPasteService,
    targetApplication: @escaping @MainActor @Sendable () -> NSRunningApplication?
  ) {
    self.repository = repository
    self.pasteService = pasteService
    self.targetApplication = targetApplication
  }

  func execute(
    action: CommandActionDescriptor,
    for command: CommandDescriptor
  ) async throws -> CommandExecutionResult {
    switch command.kind {
    case .calculator(let metadata):
      return try await executeCalculator(action: action, metadata: metadata)
    case .file(let metadata):
      return try await executeFile(action: action, metadata: metadata, title: command.title)
    case .quicklink(let metadata):
      return try await executeQuicklink(action: action, metadata: metadata)
    default:
      throw CommandExecutionError.unsupportedAction(action.id)
    }
  }

  private func executeCalculator(
    action: CommandActionDescriptor,
    metadata: CalculatorMetadata
  ) async throws -> CommandExecutionResult {
    switch action.id {
    case CalculatorActionID.copy:
      copyString(metadata.result)
      try await repository.addCalculation(expression: metadata.expression, result: metadata.result)
      return .dismiss
    case CalculatorActionID.paste:
      let item = StoredClipboardItem(
        kind: .text,
        text: metadata.result,
        contentHash: ClipboardMonitor.hash(Data(metadata.result.utf8))
      )
      do {
        try await pasteService.paste(item, into: targetApplication())
      } catch ClipboardPasteService.PasteError.eventPostingPermissionRequired {
        _ = try pasteService.copy(item)
        throw ClipboardPasteService.PasteError.eventPostingPermissionRequired
      }
      try await repository.addCalculation(expression: metadata.expression, result: metadata.result)
      return .dismiss
    case CalculatorActionID.useAgain:
      return .replaceScope(.root)
    default:
      throw CommandExecutionError.unsupportedAction(action.id)
    }
  }

  private func executeFile(
    action: CommandActionDescriptor,
    metadata: FileMetadata,
    title: String
  ) async throws -> CommandExecutionResult {
    let url = metadata.url
    guard FileManager.default.fileExists(atPath: url.path) else {
      throw CommandExecutionError.actionFailed("“\(title)” is no longer available.")
    }
    switch action.id {
    case FileActionID.open:
      NSWorkspace.shared.open(url)
    case FileActionID.openWith:
      try await chooseApplicationAndOpen(url)
    case FileActionID.reveal:
      NSWorkspace.shared.activateFileViewerSelecting([url])
    case FileActionID.getInfo:
      try showFinderInfo(for: url)
    case FileActionID.copyPath:
      copyString(url.path)
    case FileActionID.copyFile:
      NSPasteboard.general.clearContents()
      NSPasteboard.general.writeObjects([url as NSURL])
    case FileActionID.quickLook:
      previewURL = url
      guard let panel = QLPreviewPanel.shared() else { return .keepOpen }
      panel.dataSource = self
      panel.makeKeyAndOrderFront(nil)
    case FileActionID.terminal:
      let directory = url.hasDirectoryPath ? url : url.deletingLastPathComponent()
      let terminal = URL(filePath: "/System/Applications/Utilities/Terminal.app")
      let configuration = NSWorkspace.OpenConfiguration()
      _ = try await NSWorkspace.shared.open(
        [directory],
        withApplicationAt: terminal,
        configuration: configuration
      )
    case FileActionID.trash:
      guard confirmTrash(title) else { return .keepOpen }
      _ = try FileManager.default.trashItem(at: url, resultingItemURL: nil)
    default:
      throw CommandExecutionError.unsupportedAction(action.id)
    }
    return .dismiss
  }

  private func executeQuicklink(
    action: CommandActionDescriptor,
    metadata: QuicklinkMetadata
  ) async throws -> CommandExecutionResult {
    guard
      let quicklink = try await repository.quicklinks().first(where: {
        $0.id == metadata.quicklinkID
      })
    else { throw CommandExecutionError.actionFailed("That quicklink no longer exists.") }
    switch action.id {
    case QuicklinkActionID.open:
      guard let arguments = collectQuicklinkArguments(for: quicklink) else { return .keepOpen }
      let url = try URLTemplateResolver.resolve(
        template: quicklink.template,
        query: metadata.query,
        arguments: arguments
      )
      if let bundleIdentifier = quicklink.browserBundleIdentifier,
        let applicationURL = NSWorkspace.shared.urlForApplication(
          withBundleIdentifier: bundleIdentifier)
      {
        let configuration = NSWorkspace.OpenConfiguration()
        _ = try await NSWorkspace.shared.open(
          [url], withApplicationAt: applicationURL, configuration: configuration)
      } else {
        NSWorkspace.shared.open(url)
      }
      return .dismiss
    case QuicklinkActionID.copyURL:
      guard let arguments = collectQuicklinkArguments(for: quicklink) else { return .keepOpen }
      let url = try URLTemplateResolver.resolve(
        template: quicklink.template,
        query: metadata.query,
        arguments: arguments
      )
      copyString(url.absoluteString)
      return .dismiss
    case QuicklinkActionID.delete:
      guard confirmQuicklinkDelete(quicklink.name) else { return .keepOpen }
      try await repository.deleteQuicklink(id: quicklink.id)
      return .refresh
    case QuicklinkActionID.edit:
      throw CommandExecutionError.actionFailed(
        "Quicklink editing is available in Hank Settings → Commands."
      )
    default:
      throw CommandExecutionError.unsupportedAction(action.id)
    }
  }

  private func collectQuicklinkArguments(for quicklink: Quicklink) -> [String: String]? {
    let names = URLTemplateResolver.argumentNames(in: quicklink.template)
    guard !names.isEmpty else { return [:] }
    let fields = names.map { name -> NSTextField in
      let field = NSTextField(string: "")
      field.placeholderString = name
      field.setAccessibilityLabel(name)
      return field
    }
    let stack = NSStackView(views: fields)
    stack.orientation = NSUserInterfaceLayoutOrientation.vertical
    stack.spacing = 8
    stack.frame = NSRect(x: 0, y: 0, width: 360, height: CGFloat(fields.count * 32))
    let alert = NSAlert()
    alert.messageText = "Open \(quicklink.name)"
    alert.informativeText = "Enter the quicklink arguments. Values are percent encoded."
    alert.accessoryView = stack
    alert.addButton(withTitle: "Continue")
    alert.addButton(withTitle: "Cancel")
    guard alert.runModal() == .alertFirstButtonReturn else { return nil }
    return Dictionary(uniqueKeysWithValues: zip(names, fields.map { $0.stringValue }))
  }

  private func chooseApplicationAndOpen(_ url: URL) async throws {
    let panel = NSOpenPanel()
    panel.title = "Choose an Application"
    panel.directoryURL = URL(filePath: "/Applications", directoryHint: .isDirectory)
    panel.allowedContentTypes = [.application]
    panel.canChooseDirectories = false
    panel.allowsMultipleSelection = false
    guard panel.runModal() == .OK, let applicationURL = panel.url else { return }
    let configuration = NSWorkspace.OpenConfiguration()
    _ = try await NSWorkspace.shared.open(
      [url], withApplicationAt: applicationURL, configuration: configuration)
  }

  private func copyString(_ value: String) {
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(value, forType: .string)
  }

  private func showFinderInfo(for url: URL) throws {
    let escapedPath = url.path
      .replacingOccurrences(of: "\\", with: "\\\\")
      .replacingOccurrences(of: "\"", with: "\\\"")
    let source = """
      set hankItem to POSIX file "\(escapedPath)" as alias
      tell application "Finder" to open information window of hankItem
      """
    var errorInfo: NSDictionary?
    guard NSAppleScript(source: source)?.executeAndReturnError(&errorInfo) != nil else {
      let message = errorInfo?[NSAppleScript.errorMessage] as? String ?? "Finder could not show Get Info."
      throw CommandExecutionError.actionFailed(message)
    }
  }

  private func confirmTrash(_ name: String) -> Bool {
    let alert = NSAlert()
    alert.alertStyle = .warning
    alert.messageText = "Move “\(name)” to the Trash?"
    alert.informativeText = "You can recover it from the Trash until the Trash is emptied."
    alert.addButton(withTitle: "Move to Trash")
    alert.addButton(withTitle: "Cancel")
    return alert.runModal() == .alertFirstButtonReturn
  }

  private func confirmQuicklinkDelete(_ name: String) -> Bool {
    let alert = NSAlert()
    alert.alertStyle = .warning
    alert.messageText = "Delete “\(name)”?"
    alert.addButton(withTitle: "Delete")
    alert.addButton(withTitle: "Cancel")
    return alert.runModal() == .alertFirstButtonReturn
  }
}

extension CoreUtilityCommandExecutor: @preconcurrency QLPreviewPanelDataSource {
  func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int {
    previewURL == nil ? 0 : 1
  }

  func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> (any QLPreviewItem)! {
    previewURL as NSURL?
  }
}
