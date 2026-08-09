import Foundation

public actor AnthropicProvider: AIProvider {
  public nonisolated let id: AIProviderID
  public nonisolated let kind: AIProviderKind = .anthropic
  private let configuration: AIProviderConfiguration
  private let transport: any AIHTTPTransport

  public init(
    configuration: AIProviderConfiguration = AIProviderPresets.anthropic,
    transport: any AIHTTPTransport = URLSessionAITransport()
  ) throws {
    guard configuration.kind == .anthropic else {
      throw AIProviderError.invalidConfiguration("Claude requires an Anthropic provider configuration.")
    }
    _ = try AIEndpointPolicy.validate(configuration)
    self.configuration = configuration
    id = configuration.id
    self.transport = transport
  }

  public func availability() -> AIProviderAvailability { .available }

  public func validate(credential: AIProviderCredential) async throws {
    _ = try await models(credential: credential).first
  }

  public func models(credential: AIProviderCredential) async throws -> [AIModelDescriptor] {
    let key = try ProviderSupport.credentialKey(credential)
    let base = try AIEndpointPolicy.validate(configuration)
    let endpoint = ProviderSupport.queryURL(
      AIEndpointPolicy.appending("v1/models", to: base),
      items: [URLQueryItem(name: "limit", value: "1000")]
    )
    let request = try ProviderSupport.request(
      url: endpoint,
      headers: headers(key: key, credential: credential),
      timeout: configuration.requestTimeoutSeconds
    )
    let response = try await transport.data(for: request)
    try AIHTTPStatusMapper.validate(response.statusCode, headers: response.headers)
    guard let root = try ProviderSupport.decodeJSON(response.data) as? [String: Any],
      let rows = root["data"] as? [[String: Any]]
    else { throw AIProviderError.invalidResponse("Claude returned an invalid model list.") }
    return rows.compactMap { row in
      guard let rawID = row["id"] as? String else { return nil }
      let capabilities = row["capabilities"] as? [String: Any]
      var flags: Set<AIModelCapability> = [.streaming]
      if Self.supported("image_input", in: capabilities) { flags.insert(.vision) }
      if Self.supported("pdf_input", in: capabilities) { flags.insert(.pdfInput) }
      if Self.supported("structured_outputs", in: capabilities) {
        flags.insert(.structuredOutput)
      }
      flags.insert(.tools)
      flags.insert(.tokenCounting)
      return AIModelDescriptor(
        id: AIModelID(rawValue: rawID),
        providerID: id,
        displayName: row["display_name"] as? String ?? rawID,
        capabilities: flags,
        contextWindow: row["max_input_tokens"] as? Int,
        maximumOutputTokens: row["max_tokens"] as? Int
      )
    }
  }

  public func stream(
    _ request: AIRequest,
    credential: AIProviderCredential
  ) -> AsyncThrowingStream<AIStreamEvent, any Error> {
    let configuration = configuration
    let transport = transport
    return AsyncThrowingStream { continuation in
      let task = Task {
        do {
          let key = try ProviderSupport.credentialKey(credential)
          let base = try AIEndpointPolicy.validate(configuration)
          let url = AIEndpointPolicy.appending("v1/messages", to: base)
          let urlRequest = try ProviderSupport.request(
            url: url,
            method: "POST",
            headers: self.headers(key: key, credential: credential),
            body: Self.body(request),
            timeout: configuration.requestTimeoutSeconds
          )
          let lines = await transport.lineStream(for: urlRequest)
          var decoder = ServerSentEventDecoder()
          var tools: [Int: ToolCallAccumulator] = [:]
          var statusValidated = false
          for try await element in lines {
            switch element {
            case .response(let status, let headers):
              try AIHTTPStatusMapper.validate(status, headers: headers, modelID: request.modelID)
              statusValidated = true
            case .line(let line):
              guard statusValidated else { continue }
              if let event = decoder.consume(line: line) {
                try Self.handle(event, tools: &tools, continuation: continuation)
              }
            }
          }
          for event in decoder.finish() {
            try Self.handle(event, tools: &tools, continuation: continuation)
          }
          continuation.finish()
        } catch is CancellationError {
          continuation.yield(.done(.cancelled))
          continuation.finish()
        } catch {
          continuation.finish(throwing: error)
        }
      }
      continuation.onTermination = { _ in task.cancel() }
    }
  }

  private func headers(key: String, credential: AIProviderCredential) -> [String: String] {
    var output = ProviderSupport.secretHeaders(configuration: configuration, credential: credential)
    output["x-api-key"] = key
    output["anthropic-version"] = "2023-06-01"
    return output
  }

  private nonisolated static func body(_ request: AIRequest) -> [String: Any] {
    var body: [String: Any] = [
      "model": request.modelID.rawValue,
      "max_tokens": request.maximumOutputTokens,
      "stream": true,
      "messages": request.messages.filter { $0.role == .user || $0.role == .assistant }.map {
        ["role": $0.role.rawValue, "content": ProviderSupport.textBlocks($0)]
      },
    ]
    if let system = request.systemPrompt, !system.isEmpty { body["system"] = system }
    if let temperature = request.temperature { body["temperature"] = temperature }
    if !request.tools.isEmpty {
      body["tools"] = request.tools.map {
        [
          "name": $0.name,
          "description": $0.description,
          "input_schema": $0.inputSchema.foundationValue,
        ]
      }
    }
    return body
  }

  private nonisolated static func handle(
    _ event: ServerSentEvent,
    tools: inout [Int: ToolCallAccumulator],
    continuation: AsyncThrowingStream<AIStreamEvent, any Error>.Continuation
  ) throws {
    guard let object = try ProviderSupport.streamDictionary(event) else { return }
    let type = object["type"] as? String ?? event.event
    switch type {
    case "message_start":
      if let message = object["message"] as? [String: Any],
        let usage = message["usage"] as? [String: Any]
      {
        continuation.yield(.usage(AIUsage(inputTokens: usage["input_tokens"] as? Int ?? 0)))
      }
    case "content_block_start":
      guard let index = object["index"] as? Int,
        let block = object["content_block"] as? [String: Any],
        block["type"] as? String == "tool_use"
      else { return }
      tools[index] = ToolCallAccumulator(
        id: block["id"] as? String ?? "",
        name: block["name"] as? String ?? "",
        arguments: ""
      )
    case "content_block_delta":
      guard let delta = object["delta"] as? [String: Any],
        let deltaType = delta["type"] as? String
      else { return }
      if deltaType == "text_delta", let text = delta["text"] as? String {
        continuation.yield(.textDelta(text))
      } else if deltaType == "input_json_delta", let index = object["index"] as? Int,
        let partial = delta["partial_json"] as? String
      {
        tools[index, default: ToolCallAccumulator()].arguments += partial
      }
      // Extended-thinking deltas are deliberately ignored and never persisted.
    case "content_block_stop":
      if let index = object["index"] as? Int, let tool = tools.removeValue(forKey: index) {
        continuation.yield(.toolCall(try tool.completed()))
      }
    case "message_delta":
      let delta = object["delta"] as? [String: Any]
      let usage = object["usage"] as? [String: Any]
      if let usage {
        continuation.yield(
          .usage(AIUsage(outputTokens: usage["output_tokens"] as? Int ?? 0)))
      }
      if let reason = delta?["stop_reason"] as? String {
        continuation.yield(.done(ProviderSupport.finishReason(reason)))
      }
    case "error":
      let error = object["error"] as? [String: Any]
      if error?["type"] as? String == "overloaded_error" { throw AIProviderError.overloaded }
      throw AIProviderError.invalidResponse(
        error?["message"] as? String ?? "Claude stopped the stream with an error.")
    default: break
    }
  }

  private nonisolated static func supported(
    _ name: String,
    in capabilities: [String: Any]?
  ) -> Bool {
    (capabilities?[name] as? [String: Any])?["supported"] as? Bool == true
  }
}
