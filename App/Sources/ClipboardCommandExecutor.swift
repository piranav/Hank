import AppKit
import HankBuiltins
import HankKernel
import HankStore

@MainActor
final class ClipboardCommandExecutor: CommandExecutor {
  private let repository: GRDBUsageRepository
  private let imageDirectory: URL
  private let pasteService: ClipboardPasteService
  private let targetApplication: @MainActor () -> NSRunningApplication?

  init(
    repository: GRDBUsageRepository,
    imageDirectory: URL,
    pasteService: ClipboardPasteService,
    targetApplication: @escaping @MainActor () -> NSRunningApplication?
  ) {
    self.repository = repository
    self.imageDirectory = imageDirectory
    self.pasteService = pasteService
    self.targetApplication = targetApplication
  }

  func execute(
    action: CommandActionDescriptor,
    for command: CommandDescriptor
  ) async throws -> CommandExecutionResult {
    guard case .clipboard(let metadata) = command.kind,
      let item = try await repository.clipboardItem(id: metadata.itemID)
    else { throw CommandExecutionError.actionFailed("That clipboard item no longer exists.") }

    switch action.id {
    case ClipboardActionID.copy:
      _ = try pasteService.copy(item)
      return .dismiss
    case ClipboardActionID.paste:
      do {
        try await pasteService.paste(item, into: targetApplication())
      } catch ClipboardPasteService.PasteError.eventPostingPermissionRequired {
        _ = try pasteService.copy(item)
        showPermissionCard()
      }
      return .dismiss
    case ClipboardActionID.pin:
      try await repository.setClipboardPinned(id: item.id, pinned: true)
      return .refresh
    case ClipboardActionID.unpin:
      try await repository.setClipboardPinned(id: item.id, pinned: false)
      return .refresh
    case ClipboardActionID.editAndPaste:
      guard item.kind == .text, let edited = editText(item.text ?? "") else {
        return .keepOpen
      }
      let editedItem = StoredClipboardItem(
        kind: .text,
        text: edited,
        contentHash: ClipboardMonitor.hash(Data(edited.utf8))
      )
      try await pasteService.paste(editedItem, into: targetApplication())
      return .dismiss
    case ClipboardActionID.saveSnippet:
      guard let text = item.text, let snippet = makeSnippet(from: text) else { return .keepOpen }
      try await repository.saveSnippet(snippet)
      return .dismiss
    case ClipboardActionID.quickLook:
      if let url = item.fileURLs.first {
        NSWorkspace.shared.activateFileViewerSelecting([url])
      } else if let filename = item.imageFilename {
        NSWorkspace.shared.open(imageDirectory.appending(path: filename))
      }
      return .dismiss
    case ClipboardActionID.delete:
      guard confirm("Delete this clipboard item?", detail: "This cannot be undone.") else {
        return .keepOpen
      }
      if let filename = try await repository.deleteClipboardItem(id: item.id) {
        try? FileManager.default.removeItem(at: imageDirectory.appending(path: filename))
      }
      return .refresh
    case ClipboardActionID.deleteFromApp:
      guard let bundleIdentifier = item.sourceBundleIdentifier,
        confirm(
          "Delete all items from \(item.sourceApplicationName ?? "this app")?",
          detail: "Pinned items from this app will also be deleted."
        )
      else { return .keepOpen }
      let filenames = try await repository.deleteClipboardItems(
        sourceBundleIdentifier: bundleIdentifier)
      for filename in filenames {
        try? FileManager.default.removeItem(at: imageDirectory.appending(path: filename))
      }
      return .refresh
    default:
      throw CommandExecutionError.unsupportedAction(action.id)
    }
  }

  private func showPermissionCard() {
    let alert = NSAlert()
    alert.messageText = "Allow Hank to paste"
    alert.informativeText =
      "The item was copied. To let Hank paste into other apps, allow Accessibility access in System Settings."
    alert.addButton(withTitle: "Open System Settings")
    alert.addButton(withTitle: "Not Now")
    if alert.runModal() == .alertFirstButtonReturn {
      pasteService.requestEventPostingPermission()
      if let url = URL(
        string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")
      {
        NSWorkspace.shared.open(url)
      }
    }
  }

  private func editText(_ value: String) -> String? {
    let alert = NSAlert()
    alert.messageText = "Edit and Paste"
    let field = NSTextField(string: value)
    field.frame = NSRect(x: 0, y: 0, width: 420, height: 80)
    alert.accessoryView = field
    alert.addButton(withTitle: "Paste")
    alert.addButton(withTitle: "Cancel")
    return alert.runModal() == .alertFirstButtonReturn ? field.stringValue : nil
  }

  private func makeSnippet(from value: String) -> Snippet? {
    let alert = NSAlert()
    alert.messageText = "Save as Snippet"
    alert.informativeText = "Enter a unique expansion keyword."
    let field = NSTextField(string: "snippet")
    field.frame = NSRect(x: 0, y: 0, width: 300, height: 24)
    alert.accessoryView = field
    alert.addButton(withTitle: "Save")
    alert.addButton(withTitle: "Cancel")
    guard alert.runModal() == .alertFirstButtonReturn else { return nil }
    let keyword = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !keyword.isEmpty else { return nil }
    return Snippet(name: keyword, keyword: keyword, body: value)
  }

  private func confirm(_ message: String, detail: String) -> Bool {
    let alert = NSAlert()
    alert.alertStyle = .warning
    alert.messageText = message
    alert.informativeText = detail
    alert.addButton(withTitle: "Delete")
    alert.addButton(withTitle: "Cancel")
    return alert.runModal() == .alertFirstButtonReturn
  }
}
