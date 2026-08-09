import Foundation
import Testing
@testable import HankAI
import HankSecrets

private actor MockTransport: AIHTTPTransport {
  var dataResponse: AIHTTPResponse
  var streamElements: [AIHTTPStreamElement]
  private var requests: [URLRequest] = []

  init(dataResponse: AIHTTPResponse, streamElements: [AIHTTPStreamElement] = []) {
    self.dataResponse = dataResponse
    self.streamElements = streamElements
  }

  func data(for request: URLRequest) -> AIHTTPResponse {
    requests.append(request)
    return dataResponse
  }

  func lineStream(
    for request: URLRequest
  ) -> AsyncThrowingStream<AIHTTPStreamElement, any Error> {
    requests.append(request)
    let elements = streamElements
    return AsyncThrowingStream { continuation in
      for element in elements { continuation.yield(element) }
      continuation.finish()
    }
  }

  func lastRequest() -> URLRequest? { requests.last }
}

private actor StubProvider: AIProvider {
  nonisolated let id: AIProviderID = "stub"
  nonisolated let kind: AIProviderKind = .openAICompatible
  private(set) var receivedKey: String?

  func availability() -> AIProviderAvailability { .available }
  func validate(credential: AIProviderCredential) { receivedKey = credential.apiKey }
  func models(credential: AIProviderCredential) -> [AIModelDescriptor] {
    receivedKey = credential.apiKey
    return [AIModelDescriptor(id: "stub-model", providerID: id, displayName: "Stub")]
  }
  func stream(
    _ request: AIRequest,
    credential: AIProviderCredential
  ) -> AsyncThrowingStream<AIStreamEvent, any Error> {
    receivedKey = credential.apiKey
    return AsyncThrowingStream { continuation in
      continuation.yield(.textDelta("ok"))
      continuation.yield(.done(.completed))
      continuation.finish()
    }
  }

  func key() -> String? { receivedKey }
}

private actor ToolProbe: AIToolHandler {
  nonisolated let descriptor = AIToolDescriptor(
    id: "read_file", name: "read_file", description: "Read one file",
    inputSchema: .object(["type": .string("object")]), exposesLocalData: true)
  private(set) var executions = 0

  func execute(arguments: JSONValue) -> AIToolExecutionResult {
    executions += 1
    return AIToolExecutionResult(text: "contents")
  }
}

private struct ToolApproval: AIToolAuthorizer {
  let approved: Bool
  func approve(call: AIToolCall, descriptor: AIToolDescriptor) async -> Bool { approved }
}

@Suite("AI infrastructure")
struct AIInfrastructureTests {
  @Test func streamingLineDecoderPreservesSSERecordBoundaries() {
    var decoder = PreservingHTTPLineDecoder()
    let wire = Data("data: one\r\n\r\ndata: two\n\ndata: three".utf8)
    var lines = wire.compactMap { decoder.consume($0) }
    if let finalLine = decoder.finish() { lines.append(finalLine) }

    #expect(lines == ["data: one", "", "data: two", "", "data: three"])
  }

  @Test func sseDecoderHandlesArbitraryChunksAndMultilineData() {
    var decoder = ServerSentEventDecoder()
    var events: [ServerSentEvent] = []
    for chunk in [
      "event: content_block_",
      "delta\r\ndata: {\"text\":\"hel",
      "lo\"}\ndata: second\n\nid: 7\ndata: done\n\n",
    ] {
      events += decoder.ingest(Data(chunk.utf8))
    }
    events += decoder.finish()
    #expect(events.count == 2)
    #expect(events[0].event == "content_block_delta")
    #expect(events[0].data == "{\"text\":\"hello\"}\nsecond")
    #expect(events[1].id == "7")
    #expect(events[1].data == "done")
  }

  @Test func endpointPolicyRequiresExplicitApprovalForHTTP() throws {
    var configuration = AIProviderConfiguration(
      id: "custom",
      kind: .openAICompatible,
      displayName: "Custom",
      baseURL: URL(string: "http://localhost:8080")!
    )
    #expect(throws: AIProviderError.self) {
      try AIEndpointPolicy.validate(configuration)
    }
    configuration.allowsInsecureHTTP = true
    #expect(try AIEndpointPolicy.validate(configuration).absoluteString == "http://localhost:8080")
    configuration.baseURL = URL(string: "http://example.com")!
    #expect(throws: AIProviderError.self) { try AIEndpointPolicy.validate(configuration) }
  }

  @Test func presetCatalogIncludesClaudeAndExternalBYOKProviders() {
    let configurations = AIProviderPresets.defaults
    #expect(configurations.contains { $0.kind == .anthropic })
    #expect(configurations.contains { $0.id.rawValue == "openrouter" })
    #expect(configurations.contains { $0.id.rawValue == "deepseek" })
    #expect(configurations.contains { $0.kind == .appleOnDevice })
  }

  @Test func fallbackCatalogNeverGuessesMissingPricing() {
    let openAI = AIModelCatalog.models(providerID: "openai")
    #expect(openAI.isEmpty == false)
    #expect(openAI.first?.contextWindow != nil)
    #expect(
      AIModelCatalog.estimatedCost(
        usage: AIUsage(inputTokens: 1_000, outputTokens: 1_000),
        model: openAI[0]
      ) == nil
    )
  }

  @Test func anthropicUsesDirectHeadersAndStreamsClaudeEvents() async throws {
    let models = Data(
      #"{"data":[{"id":"claude-test","display_name":"Claude Test","max_input_tokens":200000,"max_tokens":8192,"capabilities":{"image_input":{"supported":true},"pdf_input":{"supported":true},"structured_outputs":{"supported":true}}}]}"#.utf8)
    let transport = MockTransport(
      dataResponse: AIHTTPResponse(statusCode: 200, data: models),
      streamElements: [
        .response(statusCode: 200, headers: [:]),
        .line("event: message_start"),
        .line(#"data: {"type":"message_start","message":{"usage":{"input_tokens":7}}}"#),
        .line(""),
        .line("event: content_block_delta"),
        .line(#"data: {"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"Hello"}}"#),
        .line(""),
        .line("event: message_delta"),
        .line(#"data: {"type":"message_delta","delta":{"stop_reason":"end_turn"},"usage":{"output_tokens":3}}"#),
        .line(""),
      ]
    )
    let provider = try AnthropicProvider(transport: transport)
    let credential = AIProviderCredential(apiKey: "sk-ant-test")
    let listed = try await provider.models(credential: credential)
    #expect(listed.first?.id.rawValue == "claude-test")
    #expect(listed.first?.capabilities.contains(.vision) == true)
    #expect(await transport.lastRequest()?.value(forHTTPHeaderField: "x-api-key") == "sk-ant-test")
    #expect(await transport.lastRequest()?.value(forHTTPHeaderField: "anthropic-version") == "2023-06-01")

    let request = AIRequest(
      modelID: "claude-test",
      messages: [AIMessage(role: .user, text: "Hi")]
    )
    var events: [AIStreamEvent] = []
    for try await event in await provider.stream(request, credential: credential) {
      events.append(event)
    }
    #expect(events.contains(.textDelta("Hello")))
    #expect(events.contains(.usage(AIUsage(inputTokens: 7))))
    #expect(events.contains(.usage(AIUsage(outputTokens: 3))))
    #expect(events.contains(.done(.completed)))
  }

  @Test func compatibleProviderIgnoresUnknownSSEEventsAndCollectsUsage() async throws {
    let transport = MockTransport(
      dataResponse: AIHTTPResponse(statusCode: 200, data: Data(#"{"data":[]}"#.utf8)),
      streamElements: [
        .response(statusCode: 200, headers: [:]),
        .line("event: future_event"),
        .line(#"data: {"future":true}"#),
        .line(""),
        .line(#"data: {"choices":[{"delta":{"content":"Hi"},"finish_reason":null}]}"#),
        .line(""),
        .line(#"data: {"choices":[],"usage":{"prompt_tokens":2,"completion_tokens":1}}"#),
        .line(""),
      ]
    )
    let configuration = AIProviderConfiguration(
      id: "custom",
      kind: .openAICompatible,
      displayName: "Custom",
      baseURL: URL(string: "https://example.com")!,
      isEnabled: true
    )
    let provider = try OpenAICompatibleProvider(configuration: configuration, transport: transport)
    let request = AIRequest(modelID: "model", messages: [AIMessage(role: .user, text: "Hi")])
    var events: [AIStreamEvent] = []
    for try await event in await provider.stream(
      request,
      credential: AIProviderCredential(apiKey: "secret")
    ) { events.append(event) }
    #expect(events.contains(.textDelta("Hi")))
    #expect(events.contains(.usage(AIUsage(inputTokens: 2, outputTokens: 1))))
  }

  @Test func openAIResponseStreamAcceptsDoneControlFrame() async throws {
    let transport = MockTransport(
      dataResponse: AIHTTPResponse(statusCode: 200, data: Data()),
      streamElements: [
        .response(statusCode: 200, headers: [:]),
        .line("event: response.output_text.delta"),
        .line(#"data: {"type":"response.output_text.delta","delta":"Hello"}"#),
        .line(""),
        .line("data: [DONE]"),
        .line(""),
      ]
    )
    let provider = try OpenAIResponsesProvider(transport: transport)
    let request = AIRequest(
      modelID: "gpt-test",
      messages: [AIMessage(role: .user, text: "Hi")]
    )

    var events: [AIStreamEvent] = []
    for try await event in await provider.stream(
      request,
      credential: AIProviderCredential(apiKey: "secret")
    ) { events.append(event) }

    #expect(events.contains(.textDelta("Hello")))
  }

  @Test func streamControlFramesAreIgnoredButMalformedPayloadsStillFail() throws {
    #expect(
      try ProviderSupport.streamDictionary(ServerSentEvent(event: nil, data: "[DONE]", id: nil))
        == nil)
    #expect(
      try ProviderSupport.streamDictionary(
        ServerSentEvent(event: "ping", data: "keep-alive", id: nil)) == nil)
    #expect(throws: AIProviderError.self) {
      try ProviderSupport.streamDictionary(
        ServerSentEvent(event: nil, data: "not-json", id: nil))
    }
  }

  @Test func serviceLoadsCredentialsOnlyForTheInvokedProvider() async throws {
    let vault = InMemoryCredentialVault()
    let service = AIService(vault: vault)
    let provider = StubProvider()
    let configuration = AIProviderConfiguration(
      id: "stub",
      kind: .openAICompatible,
      displayName: "Stub",
      baseURL: URL(string: "https://example.com")!,
      isEnabled: true,
      defaultModelID: "stub-model"
    )
    await service.register(provider, configuration: configuration)
    try await service.setAPIKey("very-secret", providerID: "stub")
    #expect(try await service.hasAPIKey(providerID: "stub"))
    _ = try await service.models(providerID: "stub")
    #expect(await provider.key() == "very-secret")
    try await service.setAPIKey(nil, providerID: "stub")
    #expect(try await service.hasAPIKey(providerID: "stub") == false)
  }

  @Test func providerPayloadHelpersPreserveExplicitImageAndDocumentContext() {
    let image = Data([0x89, 0x50, 0x4E, 0x47])
    let document = Data("pdf".utf8)
    let message = AIMessage(
      role: .user,
      content: [
        .text("Inspect these"),
        .image(data: image, mediaType: "image/png", name: "capture.png"),
        .document(data: document, mediaType: "application/pdf", name: "resume.pdf"),
      ]
    )

    let responses = ProviderSupport.responsesContent(message)
    #expect(responses.map { $0["type"] as? String } == ["input_text", "input_image", "input_file"])
    #expect((responses[1]["image_url"] as? String)?.hasPrefix("data:image/png;base64,") == true)
    #expect(responses[2]["filename"] as? String == "resume.pdf")

    let gemini = ProviderSupport.geminiParts(message)
    #expect(gemini.count == 3)
    #expect((gemini[1]["inlineData"] as? [String: String])?["mimeType"] == "image/png")

    let compatible = ProviderSupport.chatCompletionsContent(message) as? [[String: Any]]
    #expect(compatible?.count == 3)
    #expect(compatible?[1]["type"] as? String == "image_url")
  }

  @Test func usageMergingRetainsSplitProviderCounters() {
    let input = AIUsage(inputTokens: 12)
    let merged = input.merging(AIUsage(outputTokens: 7, cachedInputTokens: 3))
    #expect(merged == AIUsage(inputTokens: 12, outputTokens: 7, cachedInputTokens: 3))
  }

  @Test func toolsAlwaysRequireExplicitAuthorization() async throws {
    let registry = AIToolRegistry()
    let handler = ToolProbe()
    await registry.register(handler)
    let call = AIToolCall(id: "1", name: "read_file", arguments: .object([:]))

    await #expect(throws: AIToolRegistryError.self) {
      try await registry.execute(call, authorizer: ToolApproval(approved: false))
    }
    #expect(await handler.executions == 0)
    #expect(
      try await registry.execute(call, authorizer: ToolApproval(approved: true)).text
        == "contents")
    #expect(await handler.executions == 1)
  }
}
