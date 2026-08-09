@preconcurrency import AppKit
import HankAI
import HankStore
import SwiftUI
import UniformTypeIdentifiers

private extension String {
  var nilIfEmpty: String? {
    let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
    return trimmed.isEmpty ? nil : trimmed
  }
}

@MainActor
final class AIChatWindowController: NSWindowController, NSWindowDelegate {
  private let model: AIChatViewModel

  init(
    service: AIService,
    repository: GRDBUsageRepository,
    toolRegistry: AIToolRegistry,
    toolAuthorizer: any AIToolAuthorizer,
    selectedText: @escaping @MainActor () async throws -> String
  ) {
    model = AIChatViewModel(
      service: service,
      repository: repository,
      toolRegistry: toolRegistry,
      toolAuthorizer: toolAuthorizer,
      selectedText: selectedText
    )
    let hostingController = NSHostingController(rootView: AIChatView(model: model))
    let window = NSWindow(contentViewController: hostingController)
    window.title = "Hank AI Chat"
    window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
    window.setContentSize(NSSize(width: 980, height: 680))
    window.minSize = NSSize(width: 760, height: 520)
    window.isReleasedWhenClosed = false
    window.center()
    super.init(window: window)
    window.delegate = self
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

  func show() {
    NSApp.activate()
    showWindow(nil)
    window?.makeKeyAndOrderFront(nil)
    Task { await model.load() }
  }

  func windowWillClose(_ notification: Notification) {
    model.cancel()
  }
}

private struct AIChatProviderOption: Identifiable, Hashable {
  let configuration: AIProviderConfiguration
  let models: [AIModelDescriptor]
  var id: AIProviderID { configuration.id }
}

private struct AIChatRow: Identifiable, Hashable {
  let id: UUID
  let role: AIRole
  var text: String
  var status: StoredAIMessageStatus
}

private struct AIChatAttachmentDraft: Identifiable, Hashable {
  let id = UUID()
  let name: String
  let kind: AIAttachmentKind
  let part: AIContentPart
  let sourceURL: URL?
  let byteCount: Int
}

@MainActor
private final class AIChatViewModel: ObservableObject {
  @Published var conversations: [StoredAIConversation] = []
  @Published var rows: [AIChatRow] = []
  @Published var providers: [AIChatProviderOption] = []
  @Published var providerID = ""
  @Published var modelID = ""
  @Published var prompt = ""
  @Published var historyQuery = ""
  @Published var attachments: [AIChatAttachmentDraft] = []
  @Published var status = ""
  @Published var isStreaming = false
  @Published var toolsEnabled = false
  @Published var presets: [StoredAIPreset] = []
  @Published var presetID = ""
  @Published var systemPrompt = ""
  @Published var temperature = 0.7
  @Published var currentConversationID: UUID?

  private let service: AIService
  private let repository: GRDBUsageRepository
  private let toolRegistry: AIToolRegistry
  private let toolAuthorizer: any AIToolAuthorizer
  private let selectedText: @MainActor () async throws -> String
  private var sendTask: Task<Void, Never>?

  init(
    service: AIService,
    repository: GRDBUsageRepository,
    toolRegistry: AIToolRegistry,
    toolAuthorizer: any AIToolAuthorizer,
    selectedText: @escaping @MainActor () async throws -> String
  ) {
    self.service = service
    self.repository = repository
    self.toolRegistry = toolRegistry
    self.toolAuthorizer = toolAuthorizer
    self.selectedText = selectedText
  }

  var selectedProvider: AIChatProviderOption? {
    providers.first { $0.id.rawValue == providerID }
  }

  var availableModels: [AIModelDescriptor] { selectedProvider?.models ?? [] }

  func load() async {
    do {
      let configurations = try await repository.aiProviderConfigurations()
      var options: [AIChatProviderOption] = []
      for configuration in configurations where configuration.isEnabled {
        let hasRequiredKey = configuration.kind.requiresAPIKey
          ? try await service.hasAPIKey(providerID: configuration.id) : true
        if !hasRequiredKey {
          continue
        }
        let cached = try await repository.cachedAIModels(providerID: configuration.id)
        var models = cached
        if models.isEmpty, let defaultModelID = configuration.defaultModelID {
          models = [
            AIModelDescriptor(
              id: defaultModelID,
              providerID: configuration.id,
              displayName: defaultModelID.rawValue)
          ]
        }
        if !models.isEmpty {
          options.append(AIChatProviderOption(configuration: configuration, models: models))
        }
      }
      providers = options
      presets = try await repository.aiPresets()
      if selectedProvider == nil, let first = options.first {
        providerID = first.id.rawValue
        modelID = first.configuration.defaultModelID?.rawValue ?? first.models[0].id.rawValue
      }
      await searchHistory()
      if providers.isEmpty {
        status = "Configure a provider and default model in Hank Settings → AI."
      }
    } catch {
      status = error.localizedDescription
    }
  }

  func providerChanged() {
    guard let provider = selectedProvider else { return }
    modelID = provider.configuration.defaultModelID?.rawValue
      ?? provider.models.first?.id.rawValue ?? ""
  }

  func searchHistory() async {
    conversations = (try? await repository.aiConversations(query: historyQuery)) ?? []
  }

  func selectConversation(_ conversation: StoredAIConversation) async {
    currentConversationID = conversation.id
    providerID = conversation.providerID.rawValue
    modelID = conversation.modelID.rawValue
    systemPrompt = conversation.systemPrompt ?? ""
    let stored = (try? await repository.aiMessages(conversationID: conversation.id)) ?? []
    rows = stored.map { AIChatRow(id: $0.id, role: $0.role, text: $0.text, status: $0.status) }
    status = ""
  }

  func presetChanged() {
    guard let id = UUID(uuidString: presetID),
      let preset = presets.first(where: { $0.id == id })
    else { return }
    providerID = preset.providerID.rawValue
    modelID = preset.modelID.rawValue
    systemPrompt = preset.systemPrompt ?? ""
    temperature = preset.temperature ?? 0.7
    toolsEnabled = !preset.toolIDs.isEmpty
  }

  func newConversation() {
    cancel()
    currentConversationID = nil
    rows = []
    attachments = []
    prompt = ""
    status = ""
  }

  func deleteCurrentConversation() {
    guard let id = currentConversationID else { return }
    sendTask?.cancel()
    Task {
      do {
        try await repository.deleteAIConversation(id: id)
        newConversation()
        await searchHistory()
      } catch { status = error.localizedDescription }
    }
  }

  func send() {
    guard !isStreaming else { return }
    let text = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !text.isEmpty || !attachments.isEmpty else { return }
    guard let provider = selectedProvider, let selectedModel = AIModelID.nonempty(modelID) else {
      status = "Choose a provider and model."
      return
    }
    let drafts = attachments
    prompt = ""
    attachments = []
    isStreaming = true
    status = "Connecting to \(provider.configuration.displayName)…"

    sendTask = Task { [weak self] in
      guard let self else { return }
      do {
        let conversation = try await self.ensureConversation(
          prompt: text,
          provider: provider.configuration,
          model: selectedModel
        )
        let userMessage = StoredAIMessage(
          conversationID: conversation.id,
          role: .user,
          text: self.persistedText(text, attachments: drafts),
          providerID: provider.id,
          modelID: selectedModel
        )
        try await self.repository.saveAIMessage(userMessage)
        for draft in drafts {
          try await self.repository.saveAIAttachment(
            StoredAIAttachment(
              messageID: userMessage.id,
              kind: draft.kind,
              displayName: draft.name,
              sourceURL: draft.sourceURL,
              mediaType: Self.mediaType(for: draft.part),
              byteCount: draft.byteCount
            ))
        }
        self.rows.append(
          AIChatRow(id: userMessage.id, role: .user, text: userMessage.text, status: .completed))
        let assistantID = UUID()
        self.rows.append(
          AIChatRow(id: assistantID, role: .assistant, text: "", status: .streaming))

        let history = try await self.repository.aiMessages(conversationID: conversation.id)
          .filter { $0.status == .completed }
          .map { AIMessage(id: $0.id, role: $0.role, text: $0.text, createdAt: $0.createdAt) }
        var requestMessages = Array(history.dropLast())
        var userParts: [AIContentPart] = []
        if !text.isEmpty { userParts.append(.text(text)) }
        userParts.append(contentsOf: drafts.map(\.part))
        requestMessages.append(
          AIMessage(id: userMessage.id, role: .user, content: userParts, createdAt: userMessage.createdAt))

        var response = ""
        var usage = AIUsage()
        let descriptors = self.toolsEnabled ? await self.toolRegistry.descriptors() : []
        for round in 0..<3 {
          var toolCalls: [AIToolCall] = []
          let stream = try await self.service.stream(
            AIRequest(
              conversationID: conversation.id,
              modelID: selectedModel,
              messages: requestMessages,
              systemPrompt: conversation.systemPrompt,
              temperature: self.temperature,
              tools: descriptors
            ),
            providerID: provider.id
          )
          for try await event in stream {
            try Task.checkCancellation()
            switch event {
            case .textDelta(let delta):
              response += delta
              self.updateAssistant(id: assistantID, text: response, status: .streaming)
            case .usage(let value): usage = usage.merging(value)
            case .providerNotice(let notice): self.status = notice
            case .toolCall(let call): toolCalls.append(call)
            case .done: break
            }
          }
          guard !toolCalls.isEmpty else { break }
          var toolResults: [String] = []
          for call in toolCalls {
            do {
              let result = try await self.toolRegistry.execute(
                call, authorizer: self.toolAuthorizer)
              toolResults.append("Tool \(call.name) returned:\n\(result.text)")
            } catch {
              toolResults.append("Tool \(call.name) was unavailable or denied: \(error.localizedDescription)")
            }
          }
          requestMessages.append(
            AIMessage(
              role: .user,
              text: toolResults.joined(separator: "\n\n")
                + "\n\nContinue the answer using only the approved results above."
            ))
          self.status = "Tool round \(round + 1) completed"
        }
        let assistant = StoredAIMessage(
          id: assistantID,
          conversationID: conversation.id,
          role: .assistant,
          text: response,
          providerID: provider.id,
          modelID: selectedModel,
          usage: usage
        )
        try await self.repository.saveAIMessage(assistant)
        self.updateAssistant(id: assistantID, text: response, status: .completed)
        self.status = Self.usageText(usage)
        self.isStreaming = false
        await self.searchHistory()
      } catch is CancellationError {
        self.isStreaming = false
        self.status = "Stopped"
      } catch {
        self.isStreaming = false
        self.status = error.localizedDescription
        if let row = self.rows.last, row.role == .assistant {
          self.updateAssistant(id: row.id, text: row.text, status: .failed)
        }
      }
    }
  }

  func cancel() {
    sendTask?.cancel()
    sendTask = nil
    isStreaming = false
  }

  func addClipboard() {
    guard let text = NSPasteboard.general.string(forType: .string), !text.isEmpty else {
      status = "The clipboard has no text."
      return
    }
    attachments.append(
      AIChatAttachmentDraft(
        name: "Clipboard", kind: .clipboard, part: .text(text), sourceURL: nil,
        byteCount: text.utf8.count))
  }

  func addSelection() {
    Task {
      do {
        let text = try await selectedText()
        attachments.append(
          AIChatAttachmentDraft(
            name: "Selected Text", kind: .selection, part: .text(text), sourceURL: nil,
            byteCount: text.utf8.count))
      } catch { status = error.localizedDescription }
    }
  }

  func addFile() {
    let panel = NSOpenPanel()
    panel.canChooseDirectories = false
    panel.allowsMultipleSelection = true
    panel.message = "Choose files to send with this AI message"
    guard panel.runModal() == .OK else { return }
    for url in panel.urls {
      do {
        let data = try Data(contentsOf: url, options: .mappedIfSafe)
        guard data.count <= 20 * 1_024 * 1_024 else {
          status = "\(url.lastPathComponent) is larger than Hank's 20 MB attachment limit."
          continue
        }
        let type = (try? url.resourceValues(forKeys: [.contentTypeKey]).contentType)
        let part: AIContentPart
        let kind: AIAttachmentKind
        if type?.conforms(to: .image) == true {
          part = .image(
            data: data, mediaType: type?.preferredMIMEType ?? "image/png",
            name: url.lastPathComponent)
          kind = .image
        } else if type?.conforms(to: .pdf) == true {
          part = .document(data: data, mediaType: "application/pdf", name: url.lastPathComponent)
          kind = .document
        } else if let text = String(data: data, encoding: .utf8) {
          part = .text("File: \(url.lastPathComponent)\n\n\(text)")
          kind = .file
        } else {
          status = "\(url.lastPathComponent) is not a supported text, image, or PDF file."
          continue
        }
        attachments.append(
          AIChatAttachmentDraft(
            name: url.lastPathComponent, kind: kind, part: part, sourceURL: url,
            byteCount: data.count))
      } catch { status = error.localizedDescription }
    }
  }

  func addBrowserTab() {
    do {
      let context = try BrowserTabContextCapture.current()
      let text = "Page title: \(context.title)\nURL: \(context.url.absoluteString)"
      attachments.append(
        AIChatAttachmentDraft(
          name: context.title.isEmpty ? context.url.host() ?? "Browser Tab" : context.title,
          kind: .browser,
          part: .text(text),
          sourceURL: context.url,
          byteCount: text.utf8.count))
    } catch { status = error.localizedDescription }
  }

  func addScreenshot() {
    status = "Choose a screen region or window…"
    Task {
      do {
        let url = FileManager.default.temporaryDirectory
          .appending(path: "Hank-AI-Capture-\(UUID().uuidString).png")
        let statusCode = try await Self.captureScreenshot(to: url)
        guard statusCode == 0, FileManager.default.fileExists(atPath: url.path) else {
          self.status = "Screenshot cancelled."
          return
        }
        let data = try Data(contentsOf: url)
        attachments.append(
          AIChatAttachmentDraft(
            name: "Screen Capture", kind: .screen,
            part: .image(data: data, mediaType: "image/png", name: "Screen Capture"),
            sourceURL: url, byteCount: data.count))
        status = ""
      } catch { status = error.localizedDescription }
    }
  }

  func removeAttachment(_ id: UUID) { attachments.removeAll { $0.id == id } }

  private func ensureConversation(
    prompt: String,
    provider: AIProviderConfiguration,
    model: AIModelID
  ) async throws -> StoredAIConversation {
    if let id = currentConversationID,
      var existing = try await repository.aiConversations().first(where: { $0.id == id })
    {
      if existing.providerID != provider.id || existing.modelID != model
        || existing.systemPrompt != systemPrompt.nilIfEmpty
      {
        existing.providerID = provider.id
        existing.modelID = model
        existing.systemPrompt = systemPrompt.nilIfEmpty
        existing.updatedAt = Date()
        try await repository.saveAIConversation(existing)
      }
      return existing
    }
    let title = String(prompt.replacingOccurrences(of: "\n", with: " ").prefix(72))
    let conversation = StoredAIConversation(
      title: title.isEmpty ? "Attachment conversation" : title,
      providerID: provider.id,
      modelID: model,
      systemPrompt: systemPrompt.nilIfEmpty
    )
    try await repository.saveAIConversation(conversation)
    currentConversationID = conversation.id
    return conversation
  }

  private func updateAssistant(id: UUID, text: String, status: StoredAIMessageStatus) {
    guard let index = rows.firstIndex(where: { $0.id == id }) else { return }
    rows[index].text = text
    rows[index].status = status
  }

  private func persistedText(
    _ text: String,
    attachments: [AIChatAttachmentDraft]
  ) -> String {
    let labels = attachments.map { "[Attached: \($0.name)]" }.joined(separator: "\n")
    return [text, labels].filter { !$0.isEmpty }.joined(separator: "\n\n")
  }

  private static func mediaType(for part: AIContentPart) -> String? {
    switch part {
    case .image(_, let type, _), .document(_, let type, _): type
    case .text: "text/plain"
    case .fileReference: nil
    }
  }

  private static func usageText(_ usage: AIUsage) -> String {
    let total = usage.inputTokens + usage.outputTokens
    return total > 0 ? "\(total) tokens" : "Completed"
  }

  private static func captureScreenshot(to url: URL) async throws -> Int32 {
    try await withCheckedThrowingContinuation { continuation in
      let process = Process()
      process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
      process.arguments = ["-i", url.path]
      process.terminationHandler = { process in continuation.resume(returning: process.terminationStatus) }
      do { try process.run() } catch { continuation.resume(throwing: error) }
    }
  }
}

private extension AIModelID {
  static func nonempty(_ value: String) -> AIModelID? {
    let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
    return trimmed.isEmpty ? nil : AIModelID(rawValue: trimmed)
  }
}

private struct AIChatView: View {
  @ObservedObject var model: AIChatViewModel

  var body: some View {
    HSplitView {
      sidebar.frame(minWidth: 210, idealWidth: 240, maxWidth: 300)
      VStack(spacing: 0) {
        toolbar
        Divider()
        messages
        Divider()
        composer
      }
    }
    .frame(minWidth: 760, minHeight: 520)
  }

  private var sidebar: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack {
        Text("Conversations").font(.headline)
        Spacer()
        Button { model.newConversation() } label: { Image(systemName: "square.and.pencil") }
          .buttonStyle(.borderless)
          .help("New conversation")
      }
      TextField("Search history", text: $model.historyQuery)
        .textFieldStyle(.roundedBorder)
        .onSubmit { Task { await model.searchHistory() } }
      List(model.conversations, selection: $model.currentConversationID) { conversation in
        Button {
          Task { await model.selectConversation(conversation) }
        } label: {
          VStack(alignment: .leading, spacing: 3) {
            Text(conversation.title).lineLimit(2)
            Text(conversation.updatedAt, style: .relative)
              .font(.caption2).foregroundStyle(.secondary)
          }
          .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(.plain)
        .tag(conversation.id)
      }
      HStack {
        Button("New") { model.newConversation() }
        Spacer()
        Button(role: .destructive) { model.deleteCurrentConversation() } label: {
          Image(systemName: "trash")
        }
        .disabled(model.currentConversationID == nil)
      }
    }
    .padding(12)
  }

  private var toolbar: some View {
    HStack(spacing: 10) {
      Image(systemName: "sparkles").foregroundStyle(.orange)
      Picker("Provider", selection: $model.providerID) {
        ForEach(model.providers) { provider in
          Text(provider.configuration.displayName).tag(provider.id.rawValue)
        }
      }
      .frame(maxWidth: 240)
      .onChange(of: model.providerID) { _, _ in model.providerChanged() }
      Picker("Model", selection: $model.modelID) {
        ForEach(model.availableModels) { aiModel in
          Text(aiModel.displayName).tag(aiModel.id.rawValue)
        }
      }
      .frame(maxWidth: 300)
      if !model.presets.isEmpty {
        Picker("Preset", selection: $model.presetID) {
          Text("No Preset").tag("")
          ForEach(model.presets) { preset in
            Text(preset.name).tag(preset.id.uuidString)
          }
        }
        .frame(maxWidth: 180)
        .onChange(of: model.presetID) { _, _ in model.presetChanged() }
      }
      Spacer()
      Toggle("Tools", isOn: $model.toolsEnabled)
        .toggleStyle(.switch)
        .controlSize(.small)
        .help("Off by default. Every local-data tool call requires Allow Once confirmation.")
      if model.isStreaming {
        ProgressView().controlSize(.small)
        Button("Stop") { model.cancel() }
      }
    }
    .padding(10)
  }

  private var messages: some View {
    ScrollViewReader { proxy in
      ScrollView {
        LazyVStack(alignment: .leading, spacing: 14) {
          if model.rows.isEmpty {
            VStack(spacing: 10) {
              Image(systemName: "sparkles").font(.system(size: 30)).foregroundStyle(.orange)
              Text("Start a private AI conversation").font(.title3.bold())
              Text("Choose any configured provider. History stays in Hank's local database.")
                .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, minHeight: 320)
          }
          ForEach(model.rows) { row in
            let isUser = row.role == .user
            VStack(alignment: .leading, spacing: 5) {
              Text(isUser ? "You" : "Hank")
                .font(.caption.bold())
                .foregroundStyle(isUser ? Color.secondary : Color.orange)
              Text(row.text.isEmpty && row.status == .streaming ? "Thinking…" : row.text)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
              if row.status == .failed {
                Text("Failed").font(.caption).foregroundStyle(.red)
              }
            }
            .padding(12)
            .background(isUser ? Color.secondary.opacity(0.10) : Color.orange.opacity(0.07))
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .id(row.id)
          }
        }
        .padding(16)
      }
      .onChange(of: model.rows) { _, rows in
        if let last = rows.last { withAnimation(.easeOut(duration: 0.12)) { proxy.scrollTo(last.id) } }
      }
    }
  }

  private var composer: some View {
    VStack(alignment: .leading, spacing: 8) {
      TextField("System prompt (optional)", text: $model.systemPrompt)
        .textFieldStyle(.roundedBorder)
      if !model.attachments.isEmpty {
        ScrollView(.horizontal) {
          HStack {
            ForEach(model.attachments) { attachment in
              HStack(spacing: 5) {
                Image(systemName: "paperclip")
                Text(attachment.name).lineLimit(1)
                Button { model.removeAttachment(attachment.id) } label: {
                  Image(systemName: "xmark.circle.fill")
                }
                .buttonStyle(.borderless)
              }
              .font(.caption)
              .padding(.horizontal, 8).padding(.vertical, 5)
              .background(.quaternary, in: Capsule())
            }
          }
        }
      }
      TextEditor(text: $model.prompt)
        .font(.body)
        .frame(minHeight: 62, maxHeight: 120)
        .overlay(RoundedRectangle(cornerRadius: 7).stroke(.quaternary))
      HStack(spacing: 6) {
        Menu {
          Button("File…") { model.addFile() }
          Button("Selected Text") { model.addSelection() }
          Button("Clipboard") { model.addClipboard() }
          Button("Current Browser Tab") { model.addBrowserTab() }
          Button("Screen Capture…") { model.addScreenshot() }
        } label: { Label("Add Context", systemImage: "paperclip") }
        Text(model.status).font(.caption).foregroundStyle(.secondary).lineLimit(1)
        Spacer()
        Button("Send") { model.send() }
          .buttonStyle(.borderedProminent)
          .keyboardShortcut(.return, modifiers: .command)
          .disabled(model.isStreaming || (model.prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && model.attachments.isEmpty))
      }
    }
    .padding(12)
  }
}
