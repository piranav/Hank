import AppKit
import HankBuiltins
import HankKernel
import HankStore

@MainActor
final class SnippetCommandExecutor: CommandExecutor {
  private let repository: GRDBUsageRepository
  private let renderer: SnippetRenderer
  private let pasteService: ClipboardPasteService
  private let shellEnabled: @MainActor () -> Bool
  private let targetApplication: @MainActor () -> NSRunningApplication?
  private let openSettings: @MainActor () -> Void
  private let selectedText: @MainActor () async throws -> String?

  init(
    repository: GRDBUsageRepository,
    renderer: SnippetRenderer,
    pasteService: ClipboardPasteService,
    shellEnabled: @escaping @MainActor () -> Bool,
    targetApplication: @escaping @MainActor () -> NSRunningApplication?,
    openSettings: @escaping @MainActor () -> Void,
    selectedText: @escaping @MainActor () async throws -> String?
  ) {
    self.repository = repository
    self.renderer = renderer
    self.pasteService = pasteService
    self.shellEnabled = shellEnabled
    self.targetApplication = targetApplication
    self.openSettings = openSettings
    self.selectedText = selectedText
  }

  func execute(
    action: CommandActionDescriptor,
    for command: CommandDescriptor
  ) async throws -> CommandExecutionResult {
    guard case .snippet(let metadata) = command.kind,
      let snippet = try await repository.snippets().first(where: { $0.id == metadata.snippetID })
    else { throw CommandExecutionError.actionFailed("That snippet no longer exists.") }

    switch action.id {
    case SnippetActionID.paste, SnippetActionID.copy:
      let template = try SnippetTemplateParser.parse(snippet.body)
      let arguments = collectArguments(
        template.requiresArguments,
        defaults: template.argumentDefaults
      )
      guard template.requiresArguments.isEmpty || arguments != nil else { return .keepOpen }
      let selection = template.requiresSelection ? try await selectedText() : nil
      let rendered = try await renderer.render(
        template,
        context: SnippetRenderContext(
          clipboard: NSPasteboard.general.string(forType: .string),
          selection: selection,
          arguments: arguments ?? [:],
          shellEnabled: shellEnabled()
        )
      )
      let item = StoredClipboardItem(
        kind: .text,
        text: rendered.text,
        contentHash: ClipboardMonitor.hash(Data(rendered.text.utf8))
      )
      if action.id == SnippetActionID.paste {
        do {
          try await pasteService.paste(item, into: targetApplication())
        } catch ClipboardPasteService.PasteError.eventPostingPermissionRequired {
          _ = try pasteService.copy(item)
        }
      } else {
        _ = try pasteService.copy(item)
      }
      return .dismiss
    case SnippetActionID.edit:
      openSettings()
      return .dismiss
    case SnippetActionID.delete:
      guard confirmDelete(snippet.name) else { return .keepOpen }
      try await repository.deleteSnippet(id: snippet.id)
      return .refresh
    default:
      throw CommandExecutionError.unsupportedAction(action.id)
    }
  }

  private func collectArguments(
    _ names: [String],
    defaults: [String: String]
  ) -> [String: String]? {
    guard !names.isEmpty else { return [:] }
    let alert = NSAlert()
    alert.messageText = "Fill Snippet Arguments"
    let stack = NSStackView()
    stack.orientation = .vertical
    stack.alignment = .leading
    stack.spacing = 8
    var fields: [String: NSTextField] = [:]
    for name in names {
      let row = NSStackView()
      row.orientation = .horizontal
      row.spacing = 8
      let label = NSTextField(labelWithString: name)
      label.frame.size.width = 110
      let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
      field.stringValue = defaults[name] ?? ""
      row.addArrangedSubview(label)
      row.addArrangedSubview(field)
      stack.addArrangedSubview(row)
      fields[name] = field
    }
    stack.frame = NSRect(x: 0, y: 0, width: 390, height: CGFloat(names.count * 34))
    alert.accessoryView = stack
    alert.addButton(withTitle: "Continue")
    alert.addButton(withTitle: "Cancel")
    guard alert.runModal() == .alertFirstButtonReturn else { return nil }
    return fields.mapValues(\.stringValue)
  }

  private func confirmDelete(_ name: String) -> Bool {
    let alert = NSAlert()
    alert.alertStyle = .warning
    alert.messageText = "Delete “\(name)”?"
    alert.addButton(withTitle: "Delete")
    alert.addButton(withTitle: "Cancel")
    return alert.runModal() == .alertFirstButtonReturn
  }
}
