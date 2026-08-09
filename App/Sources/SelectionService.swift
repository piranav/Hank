@preconcurrency import AppKit
@preconcurrency import Carbon.HIToolbox
import HankAX
import HankBuiltins

@MainActor
final class SelectionService {
  private let accessibility: AccessibilityService
  private let pasteboard: ClipboardPasteService
  private let clipboardMonitor: ClipboardMonitor
  private let fallbackEnabled: @MainActor () -> Bool

  init(
    accessibility: AccessibilityService,
    pasteboard: ClipboardPasteService,
    clipboardMonitor: ClipboardMonitor,
    fallbackEnabled: @escaping @MainActor () -> Bool
  ) {
    self.accessibility = accessibility
    self.pasteboard = pasteboard
    self.clipboardMonitor = clipboardMonitor
    self.fallbackEnabled = fallbackEnabled
  }

  func capture(from application: NSRunningApplication?) async throws -> SelectionCapture {
    guard let application else { throw AXFailure.targetUnavailable }
    let target = AXTarget(
      processIdentifier: Int32(application.processIdentifier),
      bundleIdentifier: application.bundleIdentifier,
      bundleURL: application.bundleURL
    )
    do {
      return try await accessibility.captureSelectedText(target: target)
    } catch AXFailure.permissionRequired {
      throw AXFailure.permissionRequired
    } catch {
      guard fallbackEnabled() else { throw error }
      return try await captureWithPasteboard(from: application, target: target)
    }
  }

  private func captureWithPasteboard(
    from application: NSRunningApplication,
    target: AXTarget
  ) async throws -> SelectionCapture {
    guard !IsSecureEventInputEnabled() else { throw AXFailure.secureInput }
    guard CGPreflightPostEventAccess() else { throw AXFailure.permissionRequired }
    let snapshot = pasteboard.snapshotPasteboard()
    clipboardMonitor.beginCaptureSuppression()
    defer { clipboardMonitor.endCaptureSuppression() }
    application.activate()
    try await Task.sleep(for: .milliseconds(45))
    let before = NSPasteboard.general.changeCount
    pasteboard.postCopyKeystroke()
    var copiedCount: Int?
    for _ in 0..<18 {
      try await Task.sleep(for: .milliseconds(20))
      let current = NSPasteboard.general.changeCount
      if current != before {
        copiedCount = current
        break
      }
    }
    guard let copiedCount,
      let text = NSPasteboard.general.string(forType: .string),
      !text.isEmpty
    else {
      if let copiedCount {
        pasteboard.restore(snapshot, ifChangeCountEquals: copiedCount)
      }
      throw AXFailure.noSelection
    }
    pasteboard.restore(snapshot, ifChangeCountEquals: copiedCount)
    return SelectionCapture(text: text, method: .pasteboardFallback, target: target)
  }
}
