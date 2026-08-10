@preconcurrency import AppKit
@preconcurrency import Carbon.HIToolbox
import HankBuiltins
import HankEvents
import HankPermissions
import HankStore

@MainActor
final class SnippetExpansionController {
  private let repository: GRDBUsageRepository
  private let permissionCenter: PermissionCenter
  private let eventTap = GlobalEventTap()
  private let pasteService: ClipboardPasteService
  private let renderer: SnippetRenderer
  private let shellEnabled: @MainActor () -> Bool
  private let statusChanged: @MainActor (String?) -> Void
  private let selectedText: @MainActor (NSRunningApplication?) async throws -> String?

  private var snippetsByKeyword: [String: Snippet] = [:]
  private var buffer = RollingExpansionBuffer()
  private var workspaceObserver: NSObjectProtocol?
  private var isExpanding = false

  init(
    repository: GRDBUsageRepository,
    permissionCenter: PermissionCenter,
    pasteService: ClipboardPasteService,
    renderer: SnippetRenderer,
    shellEnabled: @escaping @MainActor () -> Bool,
    statusChanged: @escaping @MainActor (String?) -> Void,
    selectedText: @escaping @MainActor (NSRunningApplication?) async throws -> String?
  ) {
    self.repository = repository
    self.permissionCenter = permissionCenter
    self.pasteService = pasteService
    self.renderer = renderer
    self.shellEnabled = shellEnabled
    self.statusChanged = statusChanged
    self.selectedText = selectedText
    workspaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
      forName: NSWorkspace.didActivateApplicationNotification,
      object: nil,
      queue: .main
    ) { [weak self] _ in
      MainActor.assumeIsolated { self?.buffer.reset() }
    }
  }

  deinit {
    eventTap.stop()
    if let workspaceObserver {
      NSWorkspace.shared.notificationCenter.removeObserver(workspaceObserver)
    }
  }

  func refreshSnippets() async {
    let snippets = (try? await repository.snippets()) ?? []
    snippetsByKeyword = Dictionary(
      uniqueKeysWithValues: snippets.filter(\.isEnabled).map { ($0.keyword, $0) })
    buffer.replaceKeywords(Set(snippetsByKeyword.keys))
  }

  func setEnabled(_ enabled: Bool, requestPermissions: Bool) async -> Bool {
    guard enabled else {
      eventTap.stop()
      buffer.reset()
      statusChanged(nil)
      return false
    }
    let listenStatus =
      requestPermissions
      ? await permissionCenter.request(.inputMonitoring)
      : await permissionCenter.status(for: .inputMonitoring)
    let postingStatus =
      requestPermissions
      ? await permissionCenter.request(.eventPosting)
      : await permissionCenter.status(for: .eventPosting)
    guard listenStatus == .authorized, postingStatus == .authorized else {
      eventTap.stop()
      statusChanged(
        "Global expansion needs Input Monitoring and Accessibility access. Grant both in System Settings, then relaunch Hank."
      )
      return false
    }
    await refreshSnippets()
    let started = eventTap.start { [weak self] event in
      Task { @MainActor in self?.handle(event) }
    }
    statusChanged(started ? nil : "Hank could not create the global input event tap.")
    return started
  }

  private func handle(_ event: HankInputEvent) {
    guard !isExpanding, !IsSecureEventInputEnabled() else {
      buffer.reset()
      return
    }
    switch event {
    case .mouse, .reset:
      buffer.reset()
    case .keyDown(let keyCode, let flags, let character):
      if keyCode == 51 {
        buffer.deleteBackward()
        return
      }
      if keyCode == 36 || keyCode == 53 {
        buffer.reset()
        return
      }
      let chord = !flags.intersection([.maskCommand, .maskControl, .maskAlternate]).isEmpty
      guard let character, character.count == 1, let scalar = character.first else {
        if chord { buffer.reset() }
        return
      }
      guard let match = buffer.consume(character: scalar, hasModifierChord: chord),
        let snippet = snippetsByKeyword[match.keyword]
      else { return }
      let target = NSWorkspace.shared.frontmostApplication
      isExpanding = true
      Task { [weak self] in
        await self?.expand(snippet: snippet, match: match, target: target)
        self?.isExpanding = false
      }
    }
  }

  private func expand(
    snippet: Snippet,
    match: ExpansionMatch,
    target: NSRunningApplication?
  ) async {
    do {
      if let bundleIdentifier = target?.bundleIdentifier {
        let exclusions = try await repository.snippetExclusions(snippetID: snippet.id)
        guard !exclusions.contains(bundleIdentifier) else { return }
      }
      let template = try SnippetTemplateParser.parse(snippet.body)
      let arguments = collectArguments(
        template.requiresArguments,
        defaults: template.argumentDefaults
      )
      guard template.requiresArguments.isEmpty || arguments != nil else { return }
      let selection = template.requiresSelection ? try await selectedText(target) : nil
      let rendered = try await renderer.render(
        template,
        context: SnippetRenderContext(
          clipboard: NSPasteboard.general.string(forType: .string),
          selection: selection,
          arguments: arguments ?? [:],
          shellEnabled: shellEnabled()
        )
      )
      postBackspaces(count: match.keyword.count + 1)
      try await Task.sleep(for: .milliseconds(20))
      let pastedText = rendered.text + String(match.delimiter)
      let item = StoredClipboardItem(
        kind: .text,
        text: pastedText,
        contentHash: ClipboardMonitor.hash(Data(pastedText.utf8))
      )
      try await pasteService.paste(item, into: target)
      if let offset = rendered.cursorOffsetFromEnd {
        postLeftArrows(count: offset + 1)
      }
    } catch {
      statusChanged(error.localizedDescription)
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
    stack.spacing = 7
    var fields: [String: NSTextField] = [:]
    for name in names {
      let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 320, height: 24))
      field.placeholderString = name
      field.stringValue = defaults[name] ?? ""
      fields[name] = field
      stack.addArrangedSubview(field)
    }
    stack.frame = NSRect(x: 0, y: 0, width: 320, height: CGFloat(names.count * 31))
    alert.accessoryView = stack
    alert.addButton(withTitle: "Expand")
    alert.addButton(withTitle: "Cancel")
    guard alert.runModal() == .alertFirstButtonReturn else { return nil }
    return fields.mapValues(\.stringValue)
  }

  private func postBackspaces(count: Int) {
    for _ in 0..<count { postKey(51) }
  }

  private func postLeftArrows(count: Int) {
    for _ in 0..<count { postKey(123) }
  }

  private func postKey(_ keyCode: CGKeyCode) {
    guard let source = CGEventSource(stateID: .combinedSessionState),
      let down = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: true),
      let up = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: false)
    else { return }
    down.post(tap: .cghidEventTap)
    up.post(tap: .cghidEventTap)
  }
}
