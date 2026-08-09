import Foundation
import HankAX
import HankAI
import HankKernel
import Testing

@testable import HankStore

@Suite struct GRDBUsageRepositoryTests {
  @Test func forwardMigrationCreatesLauncherSchema() async throws {
    let repository = try makeRepository()
    let identifiers = try await repository.appliedMigrationIdentifiers()
    #expect(
      identifiers == [
        "v1.launcher_usage",
        "v2.command_customization",
        "v3.clipboard",
        "v4.calculator_history",
        "v5.quicklinks",
        "v6.emoji_and_color",
        "v7.snippets",
        "v8.window_layouts",
        "v9.ai_providers",
        "v10.ai_history",
        "v11.ai_commands_and_presets",
        "v12.snippet_completion",
        "v13.utility_documents_and_timers",
        "v14.ai_provider_controls",
        "v15.ai_message_parts",
      ])
  }

  @Test func snippetFoldersAndExclusionsRoundTrip() async throws {
    let repository = try makeRepository()
    let folder = SnippetFolder(id: "work", name: "Work", sortOrder: 1)
    try await repository.saveSnippetFolder(folder)
    #expect(try await repository.snippetFolders() == [folder])
    let snippet = Snippet(id: "reply", folderID: folder.id, name: "Reply", keyword: "reply", body: "Hello")
    try await repository.saveSnippet(snippet)
    try await repository.setSnippetExclusion(
      snippetID: snippet.id, bundleIdentifier: "com.example.private", excluded: true)
    #expect(try await repository.snippetExclusions(snippetID: snippet.id) == ["com.example.private"])
    try await repository.deleteSnippetFolder(id: folder.id)
    #expect(try await repository.snippets().first?.folderID == nil)
  }

  @Test func scratchpadTimersAndTypingResultsPersist() async throws {
    let repository = try GRDBUsageRepository(inMemoryNamed: UUID().uuidString)
    try await repository.saveScratchpadMarkdown("# Hank\nLocal note")
    #expect(try await repository.scratchpadMarkdown() == "# Hank\nLocal note")

    let timer = ScheduledUtilityTimer(
      kind: .timer, title: "Tea", fireAt: Date().addingTimeInterval(300))
    try await repository.saveScheduledTimer(timer)
    #expect(try await repository.activeScheduledTimers().map(\.id) == [timer.id])
    try await repository.finishScheduledTimer(id: timer.id)
    #expect(try await repository.activeScheduledTimers().isEmpty)

    try await repository.saveTypingResult(
      TypingPracticeResult(wordsPerMinute: 72, accuracy: 0.98, duration: 60))
  }

  @Test func aiProvidersModelsAndHistoryRoundTrip() async throws {
    let repository = try makeRepository()
    try await repository.ensureDefaultAIProviders()

    var providers = try await repository.aiProviderConfigurations()
    #expect(providers.contains { $0.kind == .anthropic })
    #expect(providers.contains { $0.kind == .appleOnDevice })

    guard var anthropic = providers.first(where: { $0.kind == .anthropic }) else {
      Issue.record("The Anthropic provider preset was not created")
      return
    }
    anthropic.isEnabled = true
    anthropic.defaultModelID = "claude-test"
    anthropic.organizationID = "org-hank"
    anthropic.projectID = "project-hank"
    anthropic.requestTimeoutSeconds = 42
    anthropic.apiStyle = .chatCompletions
    anthropic.nonSecretHeaders = ["X-Hank-Client": "beta"]
    anthropic.secretHeaderNames = ["X-Private-Token"]
    anthropic.proxy = AIProxyConfiguration(
      isEnabled: true, kind: .socks5, host: "127.0.0.1", port: 1080, username: "hank")
    try await repository.saveAIProviderConfiguration(anthropic)
    providers = try await repository.aiProviderConfigurations()
    let storedProvider = providers.first(where: { $0.id == anthropic.id })
    #expect(storedProvider?.defaultModelID == "claude-test")
    #expect(storedProvider?.organizationID == "org-hank")
    #expect(storedProvider?.projectID == "project-hank")
    #expect(storedProvider?.requestTimeoutSeconds == 42)
    #expect(storedProvider?.apiStyle == .chatCompletions)
    #expect(storedProvider?.nonSecretHeaders == ["X-Hank-Client": "beta"])
    #expect(storedProvider?.secretHeaderNames == ["X-Private-Token"])
    #expect(storedProvider?.proxy == anthropic.proxy)

    let model = AIModelDescriptor(
      id: "claude-test", providerID: anthropic.id, displayName: "Claude Test",
      capabilities: [.streaming, .tools]
    )
    try await repository.saveAIModels([model], providerID: anthropic.id)
    #expect(try await repository.cachedAIModels(providerID: anthropic.id) == [model])

    let conversation = StoredAIConversation(
      title: "Hank architecture", providerID: anthropic.id, modelID: model.id)
    try await repository.saveAIConversation(conversation)
    let message = StoredAIMessage(
      conversationID: conversation.id, branchID: UUID(), branchParentMessageID: UUID(),
      role: .assistant,
      text: "A searchable local conversation", providerID: anthropic.id, modelID: model.id,
      usage: AIUsage(inputTokens: 4, outputTokens: 7))
    try await repository.saveAIMessage(message)

    let parts = [
      StoredAIMessagePart(
        messageID: message.id, sortOrder: 0, kind: .text,
        text: "A searchable local conversation"),
      StoredAIMessagePart(
        messageID: message.id, sortOrder: 1, kind: .summary,
        text: "Clipboard text (not persisted)", displayName: "Clipboard",
        byteCount: 128, isSensitiveSummary: true),
    ]
    try await repository.saveAIMessageParts(parts, messageID: message.id)

    let messages = try await repository.aiMessages(conversationID: conversation.id)
    #expect(messages.count == 1)
    #expect(messages.first?.id == message.id)
    #expect(messages.first?.text == message.text)
    #expect(messages.first?.usage == message.usage)
    #expect(messages.first?.branchID == message.branchID)
    #expect(messages.first?.branchParentMessageID == message.branchParentMessageID)
    #expect(try await repository.aiMessageParts(messageID: message.id) == parts)
    #expect(try await repository.aiConversations(query: "searchable").map(\.id) == [conversation.id])
    try await repository.deleteAIConversation(id: conversation.id)
    #expect(try await repository.aiMessages(conversationID: conversation.id).isEmpty)
  }

  @Test func aiCommandsAndPresetsRoundTripAndCleanCustomizations() async throws {
    let repository = try makeRepository()
    let command = StoredAICommand(
      name: "Improve Writing", prompt: "Improve {selection}", outputMode: .replaceSelection)
    try await repository.saveAICommand(command)
    let commands = try await repository.aiCommands()
    #expect(commands.count == 1)
    #expect(commands.first?.id == command.id)
    #expect(commands.first?.prompt == command.prompt)
    #expect(commands.first?.outputMode == command.outputMode)

    try await repository.saveCommandCustomization(
      CommandCustomization(commandID: command.commandID, alias: "improve"))
    try await repository.deleteAICommand(id: command.id)
    #expect(try await repository.aiCommands().isEmpty)
    #expect(try await repository.commandCustomizations()[command.commandID] == nil)

    let preset = StoredAIPreset(
      name: "Private Claude", providerID: "anthropic", modelID: "claude-test",
      systemPrompt: "Be concise", temperature: 0.2, toolIDs: ["read_file"],
      defaultContexts: [.selection])
    try await repository.saveAIPreset(preset)
    let presets = try await repository.aiPresets()
    #expect(presets.count == 1)
    #expect(presets.first?.id == preset.id)
    #expect(presets.first?.name == preset.name)
    #expect(presets.first?.providerID == preset.providerID)
    #expect(presets.first?.modelID == preset.modelID)
    #expect(presets.first?.systemPrompt == preset.systemPrompt)
    #expect(presets.first?.temperature == preset.temperature)
    #expect(presets.first?.toolIDs == preset.toolIDs)
    #expect(presets.first?.defaultContexts == preset.defaultContexts)
    #expect(abs((presets.first?.createdAt ?? .distantPast).timeIntervalSince(preset.createdAt)) < 0.001)
    #expect(abs((presets.first?.updatedAt ?? .distantPast).timeIntervalSince(preset.updatedAt)) < 0.001)
    try await repository.deleteAIPreset(id: preset.id)
    #expect(try await repository.aiPresets().isEmpty)
  }

  @Test func windowLayoutsRoundTripAndDeleteTheirCommandCustomization() async throws {
    let repository = try makeRepository()
    let layout = WindowLayout(
      id: "layout-id",
      name: "Coding",
      isMultiWindow: true,
      slots: [
        WindowLayoutSlot(
          id: "slot-id",
          bundleIdentifier: "com.apple.TextEdit",
          titlePattern: "*README*",
          frame: NormalizedWindowFrame(x: 0, y: 0, width: 0.7, height: 1),
          displayIdentifier: "display-1"
        )
      ]
    )
    try await repository.saveWindowLayout(layout)
    let stored = try await repository.windowLayouts()
    #expect(stored.count == 1)
    #expect(stored.first?.id == layout.id)
    #expect(stored.first?.name == layout.name)
    #expect(stored.first?.isMultiWindow == layout.isMultiWindow)
    #expect(stored.first?.slots == layout.slots)
    #expect(abs((stored.first?.createdAt ?? .distantPast).timeIntervalSince(layout.createdAt)) < 0.001)
    #expect(abs((stored.first?.updatedAt ?? .distantPast).timeIntervalSince(layout.updatedAt)) < 0.001)

    try await repository.saveCommandCustomization(
      CommandCustomization(commandID: "layout.layout-id", alias: "code")
    )
    try await repository.deleteWindowLayout(id: layout.id)
    #expect(try await repository.windowLayouts().isEmpty)
    #expect(try await repository.commandCustomizations()["layout.layout-id"] == nil)
  }

  @Test func useAndNormalizedQueryLearningArePersisted() async throws {
    let repository = try makeRepository()
    let commandID: CommandID = "app.example"
    let usedAt = Date(timeIntervalSince1970: 1_700_000_000)
    try await repository.recordUse(commandID: commandID, query: "  ExÁmple ", at: usedAt)
    try await repository.recordUse(
      commandID: commandID, query: "example", at: usedAt.addingTimeInterval(5))

    let snapshot = try await repository.snapshot()
    #expect(snapshot.statistics[commandID]?.useCount == 2)
    #expect(snapshot.statistics[commandID]?.lastUsedAt == usedAt.addingTimeInterval(5))
    #expect(snapshot.querySelections["example"]?[commandID] == 2)
  }

  @Test func favoriteCanBeEnabledAndDisabled() async throws {
    let repository = try makeRepository()
    let commandID: CommandID = "app.favorite"
    try await repository.setFavorite(commandID: commandID, isFavorite: true)
    var snapshot = try await repository.snapshot()
    #expect(snapshot.preferences[commandID]?.isFavorite == true)
    #expect(snapshot.preferences[commandID]?.favoriteOrder == 0)

    try await repository.setFavorite(commandID: commandID, isFavorite: false)
    snapshot = try await repository.snapshot()
    #expect(snapshot.preferences[commandID]?.isFavorite == false)
    #expect(snapshot.preferences[commandID]?.favoriteOrder == nil)
  }

  @Test func clipboardDeduplicatesAndKeepsFTSInSync() async throws {
    let repository = try makeRepository()
    let first = StoredClipboardItem(
      id: "first",
      kind: .text,
      text: "Hank clipboard",
      contentHash: "same",
      capturedAt: Date(timeIntervalSince1970: 10)
    )
    let second = StoredClipboardItem(
      id: "second",
      kind: .text,
      text: "Hank clipboard updated",
      recognizedText: "searchable OCR words",
      contentHash: "same",
      capturedAt: Date(timeIntervalSince1970: 20)
    )
    try await repository.saveClipboardItem(first)
    try await repository.saveClipboardItem(second)

    let all = try await repository.clipboardItems()
    #expect(all.count == 1)
    #expect(all.first?.id == "first")
    #expect(all.first?.capturedAt == Date(timeIntervalSince1970: 20))
    #expect(try await repository.clipboardItems(query: "OCR").count == 1)

    _ = try await repository.deleteClipboardItem(id: "first")
    #expect(try await repository.clipboardItems(query: "OCR").isEmpty)
  }

  private func makeRepository() throws -> GRDBUsageRepository {
    let root = FileManager.default.temporaryDirectory
      .appending(path: "HankStoreTests-\(UUID().uuidString)", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    return try GRDBUsageRepository(databaseURL: root.appending(path: "test.sqlite"))
  }
}
