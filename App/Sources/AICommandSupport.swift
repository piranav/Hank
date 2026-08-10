@preconcurrency import AppKit
import CryptoKit
import HankAI
import HankAX
import HankKernel
import HankStore

enum AIScope {
  static let ask: CommandScopeID = "ai.ask"
}

enum AIActionID {
  static let run: CommandActionID = "ai.run"
  static let openChat: CommandActionID = "ai.chat"
}

enum AICommandFactory {
  static let askRoot = CommandDescriptor(
    id: "builtin.ai.ask",
    title: "Ask Hank AI",
    subtitle: "Ask a one-off question with the configured model",
    icon: .systemSymbol("sparkles"),
    keywords: ["ai", "ask", "claude", "chatgpt", "gemini", "local model"],
    mode: .view(AIScope.ask),
    kind: .scope(AIScope.ask),
    actions: [CommandActionDescriptor(id: AIActionID.run, title: "Ask")]
  )

  static let chatRoot = CommandDescriptor(
    id: "builtin.ai.chat",
    title: "Open AI Chat",
    subtitle: "Continue a local conversation with any configured provider",
    icon: .systemSymbol("bubble.left.and.bubble.right.fill"),
    keywords: ["ai", "chat", "conversation", "claude", "chatgpt"],
    kind: .ai(AICommandMetadata(source: .chat)),
    actions: [CommandActionDescriptor(id: AIActionID.openChat, title: "Open Chat")]
  )

  static func quickAsk(prompt: String, fallback: Bool = true) -> CommandDescriptor {
    CommandDescriptor(
      id: CommandID(rawValue: "ai.ask.\(stableHash(prompt))"),
      title: "Ask Hank AI: \(prompt)",
      subtitle: "Streams with your default configured provider",
      icon: .systemSymbol("sparkles"),
      keywords: ["ai", "ask"],
      mode: fallback ? .fallback : .noView,
      kind: .ai(AICommandMetadata(source: .quickAsk, prompt: prompt)),
      actions: [CommandActionDescriptor(id: AIActionID.run, title: "Ask AI")]
    )
  }

  static func saved(_ command: StoredAICommand) -> CommandDescriptor {
    var permissions: Set<PermissionKind> = []
    if command.prompt.contains("{selection}") || command.outputMode == .replaceSelection
      || command.outputMode == .paste || command.outputMode == .append
    {
      permissions.insert(.eventPosting)
    }
    return CommandDescriptor(
      id: command.commandID,
      title: command.name,
      subtitle: "AI Command · \(command.outputMode.displayName)",
      icon: .systemSymbol("wand.and.stars"),
      keywords: ["ai", "prompt", "transform", command.prompt],
      requiredPermissions: permissions,
      kind: .ai(
        AICommandMetadata(
          source: .savedCommand,
          storedCommandID: command.id.uuidString
        )),
      actions: [CommandActionDescriptor(id: AIActionID.run, title: "Run AI Command")]
    )
  }

  private static func stableHash(_ value: String) -> String {
    SHA256.hash(data: Data(value.utf8)).prefix(8).map { String(format: "%02x", $0) }.joined()
  }
}

enum BrowserTabContextCapture {
  static func current() throws -> (title: String, url: URL) {
    let browsers: [(String, Bool)] = [
      ("com.apple.Safari", true), ("com.google.Chrome", false),
      ("company.thebrowser.Browser", false), ("com.brave.Browser", false),
    ]
    guard let browser = browsers.first(where: {
      !NSRunningApplication.runningApplications(withBundleIdentifier: $0.0).isEmpty
    }) else {
      throw AIProviderError.unavailable("Open Safari, Chrome, Arc, or Brave first.")
    }
    let tab = browser.1 ? "current tab of front window" : "active tab of front window"
    let source = """
      tell application id "\(browser.0)"
        set hankTab to \(tab)
        return (name of hankTab) & "|||HANK|||" & (URL of hankTab)
      end tell
      """
    var errorInfo: NSDictionary?
    guard let value = NSAppleScript(source: source)?.executeAndReturnError(&errorInfo).stringValue,
      let separator = value.range(of: "|||HANK|||"),
      let url = URL(string: String(value[separator.upperBound...]))
    else {
      let detail = errorInfo?[NSAppleScript.errorMessage] as? String
      throw AIProviderError.unavailable(
        detail ?? "Hank could not read the current browser tab. Check Automation access.")
    }
    return (String(value[..<separator.lowerBound]), url)
  }
}

enum BrowserReadableText {
  static func fetch(_ url: URL) async throws -> String {
    guard let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http" else {
      throw AIProviderError.invalidConfiguration("Browser context supports HTTP and HTTPS pages only.")
    }
    let configuration = URLSessionConfiguration.ephemeral
    configuration.timeoutIntervalForRequest = 10
    configuration.timeoutIntervalForResource = 15
    configuration.urlCache = nil
    let delegate = RedirectLimitDelegate(limit: 5)
    let session = URLSession(configuration: configuration, delegate: delegate, delegateQueue: nil)
    defer { session.invalidateAndCancel() }
    var request = URLRequest(url: url)
    request.setValue("text/html,text/plain;q=0.9", forHTTPHeaderField: "Accept")
    let (data, response) = try await session.data(for: request)
    guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
      throw AIProviderError.transport(
        "The browser page returned HTTP \((response as? HTTPURLResponse)?.statusCode ?? 0).")
    }
    guard data.count <= 2 * 1_024 * 1_024 else {
      throw AIProviderError.contextWindowExceeded
    }
    guard let source = String(data: data, encoding: .utf8) else {
      throw AIProviderError.invalidResponse("The browser page is not UTF-8 text.")
    }
    let type = http.value(forHTTPHeaderField: "Content-Type")?.lowercased() ?? ""
    let readable = type.contains("html") ? stripHTML(source) : source
    return String(readable.trimmingCharacters(in: .whitespacesAndNewlines).prefix(200_000))
  }

  private static func stripHTML(_ source: String) -> String {
    var value = source
    for pattern in [#"(?is)<script\b[^>]*>.*?</script>"#, #"(?is)<style\b[^>]*>.*?</style>"#,
      #"(?is)<noscript\b[^>]*>.*?</noscript>"#]
    {
      value = value.replacingOccurrences(of: pattern, with: " ", options: .regularExpression)
    }
    value = value.replacingOccurrences(
      of: #"(?i)</(p|div|li|h[1-6]|tr|section|article)>"#,
      with: "\n", options: .regularExpression)
    value = value.replacingOccurrences(of: #"(?s)<[^>]+>"#, with: " ", options: .regularExpression)
    let entities = ["&amp;": "&", "&lt;": "<", "&gt;": ">", "&quot;": "\"", "&#39;": "'"]
    for (entity, replacement) in entities {
      value = value.replacingOccurrences(of: entity, with: replacement)
    }
    return value.replacingOccurrences(of: #"[ \t]+"#, with: " ", options: .regularExpression)
      .replacingOccurrences(of: #"\n\s*\n+"#, with: "\n\n", options: .regularExpression)
  }
}

private final class RedirectLimitDelegate: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
  private let limit: Int
  private let lock = NSLock()
  private var count = 0

  init(limit: Int) { self.limit = limit }

  func urlSession(
    _ session: URLSession,
    task: URLSessionTask,
    willPerformHTTPRedirection response: HTTPURLResponse,
    newRequest request: URLRequest,
    completionHandler: @escaping (URLRequest?) -> Void
  ) {
    lock.lock()
    count += 1
    let allowed = count <= limit
    lock.unlock()
    completionHandler(allowed ? request : nil)
  }
}

extension AICommandOutputMode {
  fileprivate var displayName: String {
    switch self {
    case .show: "Show Result"
    case .copy: "Copy Result"
    case .paste: "Paste Result"
    case .replaceSelection: "Replace Selection"
    case .append: "Append Result"
    }
  }
}

struct AIAskProvider: CommandProvider {
  let id: ProviderID = "ai.ask.provider"
  let scopes: Set<CommandScopeID> = [AIScope.ask]

  func rootCommands() async -> [CommandDescriptor] { [AICommandFactory.askRoot] }

  func search(_ request: ProviderSearchRequest) -> AsyncThrowingStream<SearchBatch, Error> {
    AsyncThrowingStream { continuation in
      let prompt = request.query.trimmingCharacters(in: .whitespacesAndNewlines)
      let results = prompt.isEmpty
        ? []
        : [
          RankedResult(
            command: AICommandFactory.quickAsk(prompt: prompt, fallback: false),
            score: Double.greatestFiniteMagnitude,
            matchedCharacterOffsets: [],
            isFavorite: false
          )
        ]
      continuation.yield(
        SearchBatch(
          providerID: id,
          scope: request.scope,
          revision: request.revision,
          results: results
        ))
      continuation.finish()
    }
  }
}

@MainActor
final class AICommandExecutor: CommandExecutor {
  typealias Presenter = @MainActor (
    _ title: String, _ metadata: String, _ text: String, _ isStreaming: Bool
  ) -> Void

  private let service: AIService
  private let repository: GRDBUsageRepository
  private let accessibility: AccessibilityService
  private let selectionService: SelectionService
  private let pasteService: ClipboardPasteService
  private let targetApplication: @MainActor () -> NSRunningApplication?
  private let defaultProviderID: @MainActor () -> AIProviderID?
  private let presenter: Presenter
  private let openChat: @MainActor () -> Void

  init(
    service: AIService,
    repository: GRDBUsageRepository,
    accessibility: AccessibilityService,
    selectionService: SelectionService,
    pasteService: ClipboardPasteService,
    targetApplication: @escaping @MainActor () -> NSRunningApplication?,
    defaultProviderID: @escaping @MainActor () -> AIProviderID?,
    presenter: @escaping Presenter,
    openChat: @escaping @MainActor () -> Void
  ) {
    self.service = service
    self.repository = repository
    self.accessibility = accessibility
    self.selectionService = selectionService
    self.pasteService = pasteService
    self.targetApplication = targetApplication
    self.defaultProviderID = defaultProviderID
    self.presenter = presenter
    self.openChat = openChat
  }

  func execute(
    action: CommandActionDescriptor,
    for command: CommandDescriptor
  ) async throws -> CommandExecutionResult {
    guard case .ai(let metadata) = command.kind else {
      throw CommandExecutionError.unsupportedAction(action.id)
    }
    if action.id == AIActionID.openChat || metadata.source == .chat {
      openChat()
      return .dismiss
    }
    guard action.id == AIActionID.run else {
      throw CommandExecutionError.unsupportedAction(action.id)
    }

    let resolved = try await resolve(metadata: metadata, title: command.title)
    let provider = try await resolveProvider(
      preferredProvider: resolved.providerID,
      preferredModel: resolved.modelID
    )
    let conversation = StoredAIConversation(
      title: Self.conversationTitle(resolved.historyPrompt),
      providerID: provider.configuration.id,
      modelID: provider.modelID,
      systemPrompt: resolved.systemPrompt
    )
    try await repository.saveAIConversation(conversation)
    try await repository.saveAIMessage(
      StoredAIMessage(
        conversationID: conversation.id,
        role: .user,
        text: resolved.historyPrompt,
        providerID: provider.configuration.id,
        modelID: provider.modelID
      ))

    let providerName = provider.configuration.displayName
    presenter(command.title, "\(providerName) · \(provider.modelID.rawValue)", "", true)
    var response = ""
    var usage = AIUsage()
    let assistantID = UUID()
    do {
      let stream = try await service.stream(
        AIRequest(
          conversationID: conversation.id,
          modelID: provider.modelID,
          messages: [AIMessage(role: .user, text: resolved.prompt)],
          systemPrompt: resolved.systemPrompt
        ),
        providerID: provider.configuration.id
      )
      for try await event in stream {
        try Task.checkCancellation()
        switch event {
        case .textDelta(let delta):
          response += delta
          presenter(
            command.title,
            "\(providerName) · \(provider.modelID.rawValue)",
            response,
            true
          )
        case .usage(let update): usage = usage.merging(update)
        case .providerNotice(let notice):
          presenter(command.title, notice, response, true)
        case .toolCall(let tool):
          response += "\n\nTool request blocked pending approval: \(tool.name)"
        case .done: break
        }
      }
      guard !response.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
        throw AIProviderError.invalidResponse("The provider returned an empty response.")
      }
      try await repository.saveAIMessage(
        StoredAIMessage(
          id: assistantID,
          conversationID: conversation.id,
          role: .assistant,
          text: response,
          providerID: provider.configuration.id,
          modelID: provider.modelID,
          usage: usage
        ))
      let knownModel = (
        (try? await repository.cachedAIModels(providerID: provider.configuration.id)) ?? []
      ).first { $0.id == provider.modelID }
        ?? AIModelCatalog.models(providerID: provider.configuration.id).first {
          $0.id == provider.modelID
        }
      let completionMetadata = Self.usageLabel(
        provider: providerName, model: provider.modelID, usage: usage,
        descriptor: knownModel)
      presenter(command.title, completionMetadata, response, false)
      try await applyOutput(resolved.outputMode, response: response)
      return .keepOpen
    } catch {
      try? await repository.saveAIMessage(
        StoredAIMessage(
          id: assistantID,
          conversationID: conversation.id,
          role: .assistant,
          text: response,
          providerID: provider.configuration.id,
          modelID: provider.modelID,
          status: error is CancellationError ? .cancelled : .failed,
          usage: usage,
          errorSummary: error.localizedDescription
        ))
      if error is CancellationError {
        presenter(command.title, "Stopped", response, false)
      } else {
        presenter(command.title, error.localizedDescription, response, false)
      }
      // Keep provider failures in the inline surface so Retry and Copy remain
      // available instead of replacing the response with a modal alert.
      return .keepOpen
    }
  }

  private func resolve(
    metadata: AICommandMetadata,
    title: String
  ) async throws -> (
    prompt: String,
    historyPrompt: String,
    systemPrompt: String?,
    providerID: AIProviderID?,
    modelID: AIModelID?,
    outputMode: AICommandOutputMode
  ) {
    switch metadata.source {
    case .quickAsk:
      guard let prompt = metadata.prompt?.trimmingCharacters(in: .whitespacesAndNewlines),
        !prompt.isEmpty
      else { throw AIProviderError.invalidConfiguration("Enter a question first.") }
      return (prompt, prompt, nil, nil, nil, .show)
    case .savedCommand:
      guard let rawID = metadata.storedCommandID,
        let id = UUID(uuidString: rawID),
        let stored = try await repository.aiCommands().first(where: { $0.id == id })
      else { throw AIProviderError.invalidConfiguration("That AI command no longer exists.") }
      var prompt = stored.prompt
      var historyPrompt = stored.prompt
      if prompt.contains("{argument}") {
        guard let argument = collectArgument(title: stored.name) else {
          throw CancellationError()
        }
        prompt = prompt.replacingOccurrences(of: "{argument}", with: argument)
        historyPrompt = historyPrompt.replacingOccurrences(of: "{argument}", with: argument)
      }
      if prompt.contains("{clipboard}") {
        let clipboard = NSPasteboard.general.string(forType: .string) ?? ""
        prompt = prompt.replacingOccurrences(of: "{clipboard}", with: clipboard)
        historyPrompt = historyPrompt.replacingOccurrences(
          of: "{clipboard}", with: "[Clipboard context was sent but not persisted]")
      }
      if prompt.contains("{selection}") {
        let selection = try await selectionService.capture(from: targetApplication()).text
        prompt = prompt.replacingOccurrences(of: "{selection}", with: selection)
        historyPrompt = historyPrompt.replacingOccurrences(
          of: "{selection}", with: "[Selected text was sent but not persisted]")
      }
      if prompt.contains("{browser_tab}") {
        let tab = try BrowserTabContextCapture.current()
        let context = "\(tab.title)\n\(tab.url.absoluteString)"
        prompt = prompt.replacingOccurrences(of: "{browser_tab}", with: context)
        historyPrompt = historyPrompt.replacingOccurrences(of: "{browser_tab}", with: context)
      }
      return (
        prompt, historyPrompt, stored.systemPrompt, stored.providerID, stored.modelID,
        stored.outputMode
      )
    case .chat:
      throw AIProviderError.invalidConfiguration("Open AI Chat to start a conversation.")
    }
  }

  private func resolveProvider(
    preferredProvider: AIProviderID?,
    preferredModel: AIModelID?
  ) async throws -> (configuration: AIProviderConfiguration, modelID: AIModelID) {
    let configurations = try await repository.aiProviderConfigurations()
    let ordered: [AIProviderConfiguration]
    if let preferredProvider,
      let selected = configurations.first(where: { $0.id == preferredProvider })
    {
      ordered = [selected]
    } else if let defaultProviderID = defaultProviderID(),
      let selected = configurations.first(where: { $0.id == defaultProviderID })
    {
      ordered = [selected] + configurations.filter { $0.id != defaultProviderID }
    } else {
      ordered = configurations.sorted {
        if $0.kind == .appleOnDevice { return true }
        if $1.kind == .appleOnDevice { return false }
        return $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending
      }
    }
    for configuration in ordered where configuration.isEnabled {
      if configuration.kind.requiresAPIKey,
        (try? await service.hasAPIKey(providerID: configuration.id)) != true
      {
        continue
      }
      guard case .available = await service.availability(providerID: configuration.id) else {
        continue
      }
      if let model = preferredModel ?? configuration.defaultModelID {
        return (configuration, model)
      }
    }
    throw AIProviderError.unavailable(
      "No ready AI provider has a default model. Open Hank Settings → AI, enable a provider, save its key, refresh models, and select a model."
    )
  }

  private func collectArgument(title: String) -> String? {
    let alert = NSAlert()
    alert.messageText = title
    alert.informativeText = "Enter the value for {argument}."
    let input = NSTextField(frame: NSRect(x: 0, y: 0, width: 360, height: 24))
    input.placeholderString = "What should Hank work on?"
    alert.accessoryView = input
    alert.addButton(withTitle: "Run")
    alert.addButton(withTitle: "Cancel")
    alert.window.initialFirstResponder = input
    guard alert.runModal() == .alertFirstButtonReturn else { return nil }
    let value = input.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
    return value.isEmpty ? nil : value
  }

  private func applyOutput(_ mode: AICommandOutputMode, response: String) async throws {
    switch mode {
    case .show:
      return
    case .copy:
      let pasteboard = NSPasteboard.general
      pasteboard.clearContents()
      guard pasteboard.setString(response, forType: .string) else {
        throw CommandExecutionError.actionFailed("The AI result could not be copied.")
      }
    case .paste, .replaceSelection, .append:
      let target = targetApplication()
      if mode == .append, let target {
        try await accessibility.moveCaretAfterSelection(
          target: AXTarget(
            processIdentifier: Int32(target.processIdentifier),
            bundleIdentifier: target.bundleIdentifier,
            bundleURL: target.bundleURL
          ))
      }
      let digest = SHA256.hash(data: Data(response.utf8)).map { String(format: "%02x", $0) }
        .joined()
      let item = StoredClipboardItem(kind: .text, text: response, contentHash: digest)
      try await pasteService.paste(item, into: target)
    }
  }

  private static func conversationTitle(_ prompt: String) -> String {
    let oneLine = prompt.replacingOccurrences(of: "\n", with: " ")
      .trimmingCharacters(in: .whitespacesAndNewlines)
    return String(oneLine.prefix(72))
  }

  private static func usageLabel(
    provider: String,
    model: AIModelID,
    usage: AIUsage,
    descriptor: AIModelDescriptor?
  ) -> String {
    let tokens = usage.inputTokens + usage.outputTokens
    var value = tokens > 0
      ? "\(provider) · \(model.rawValue) · \(tokens) tokens"
      : "\(provider) · \(model.rawValue)"
    if let descriptor,
      let cost = AIModelCatalog.estimatedCost(usage: usage, model: descriptor)
    {
      value += " · est. $\(NSDecimalNumber(decimal: cost).stringValue)"
    } else if tokens > 0 {
      value += " · cost unknown"
    }
    return value
  }
}
