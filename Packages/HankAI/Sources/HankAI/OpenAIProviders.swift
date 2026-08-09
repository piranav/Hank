import Foundation

public actor OpenAIResponsesProvider: AIProvider {
  public nonisolated let id: AIProviderID
  public nonisolated let kind: AIProviderKind = .openAI
  private let configuration: AIProviderConfiguration
  private let transport: any AIHTTPTransport

  public init(
    configuration: AIProviderConfiguration = AIProviderPresets.openAI,
    transport: any AIHTTPTransport = URLSessionAITransport()
  ) throws {
    guard configuration.kind == .openAI else {
      throw AIProviderError.invalidConfiguration("The OpenAI adapter needs an OpenAI configuration.")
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
    let request = try ProviderSupport.request(
      url: AIEndpointPolicy.appending("v1/models", to: base),
      headers: headers(key: key, credential: credential),
      timeout: configuration.requestTimeoutSeconds
    )
    let response = try await transport.data(for: request)
    try AIHTTPStatusMapper.validate(response.statusCode, headers: response.headers)
    guard let object = try ProviderSupport.decodeJSON(response.data) as? [String: Any],
      let rows = object["data"] as? [[String: Any]]
    else { throw AIProviderError.invalidResponse("OpenAI returned an invalid model list.") }
    return rows.compactMap { row in
      guard let raw = row["id"] as? String else { return nil }
      return AIModelDescriptor(
        id: AIModelID(rawValue: raw), providerID: id, displayName: raw,
        capabilities: [.streaming, .tools, .structuredOutput, .vision, .tokenCounting])
    }.sorted { $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending }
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
          let urlRequest = try ProviderSupport.request(
            url: AIEndpointPolicy.appending("v1/responses", to: base),
            method: "POST",
            headers: self.headers(key: key, credential: credential),
            body: Self.body(request),
            timeout: configuration.requestTimeoutSeconds
          )
          let lines = await transport.lineStream(for: urlRequest)
          var decoder = ServerSentEventDecoder()
          for try await element in lines {
            switch element {
            case .response(let status, let headers):
              try AIHTTPStatusMapper.validate(status, headers: headers, modelID: request.modelID)
            case .line(let line):
              if let event = decoder.consume(line: line) {
                try Self.handle(event, continuation: continuation)
              }
            }
          }
          for event in decoder.finish() { try Self.handle(event, continuation: continuation) }
          continuation.finish()
        } catch is CancellationError {
          continuation.yield(.done(.cancelled)); continuation.finish()
        } catch { continuation.finish(throwing: error) }
      }
      continuation.onTermination = { _ in task.cancel() }
    }
  }

  private func headers(key: String, credential: AIProviderCredential) -> [String: String] {
    var headers = ProviderSupport.secretHeaders(configuration: configuration, credential: credential)
    headers["Authorization"] = "Bearer \(key)"
    if let organizationID = configuration.organizationID, !organizationID.isEmpty {
      headers["OpenAI-Organization"] = organizationID
    }
    if let projectID = configuration.projectID, !projectID.isEmpty {
      headers["OpenAI-Project"] = projectID
    }
    return headers
  }

  private nonisolated static func body(_ request: AIRequest) -> [String: Any] {
    var body: [String: Any] = [
      "model": request.modelID.rawValue,
      "stream": true,
      "input": request.messages.filter { $0.role != .system }.map {
        ["role": $0.role.rawValue, "content": ProviderSupport.responsesContent($0)]
      },
      "max_output_tokens": request.maximumOutputTokens,
    ]
    if let system = request.systemPrompt, !system.isEmpty { body["instructions"] = system }
    if let temperature = request.temperature { body["temperature"] = temperature }
    if !request.tools.isEmpty {
      body["tools"] = request.tools.map {
        [
          "type": "function", "name": $0.name, "description": $0.description,
          "parameters": $0.inputSchema.foundationValue,
        ]
      }
    }
    return body
  }

  private nonisolated static func handle(
    _ event: ServerSentEvent,
    continuation: AsyncThrowingStream<AIStreamEvent, any Error>.Continuation
  ) throws {
    guard let object = try ProviderSupport.streamDictionary(event) else { return }
    let type = object["type"] as? String ?? event.event
    switch type {
    case "response.output_text.delta":
      if let delta = object["delta"] as? String { continuation.yield(.textDelta(delta)) }
    case "response.output_item.done":
      if let item = object["item"] as? [String: Any], item["type"] as? String == "function_call",
        let name = item["name"] as? String
      {
        continuation.yield(
          .toolCall(
            AIToolCall(
              id: item["call_id"] as? String ?? item["id"] as? String ?? UUID().uuidString,
              name: name,
              arguments: try ProviderSupport.parseToolArguments(item["arguments"])
            )))
      }
    case "response.completed":
      let response = object["response"] as? [String: Any]
      if let usage = response?["usage"] as? [String: Any] {
        let details = usage["input_tokens_details"] as? [String: Any]
        continuation.yield(
          .usage(
            AIUsage(
              inputTokens: usage["input_tokens"] as? Int ?? 0,
              outputTokens: usage["output_tokens"] as? Int ?? 0,
              cachedInputTokens: details?["cached_tokens"] as? Int ?? 0
            )))
      }
      continuation.yield(.done(.completed))
    case "response.incomplete":
      continuation.yield(.done(.length))
    case "response.failed", "error":
      let response = object["response"] as? [String: Any]
      let responseError = response?["error"] as? [String: Any]
      let streamError = object["error"] as? [String: Any]
      throw AIProviderError.invalidResponse(
        streamError?["message"] as? String
          ?? responseError?["message"] as? String
          ?? "OpenAI stopped the response with an error.")
    default: break
    }
  }
}

public actor OpenAICompatibleProvider: AIProvider {
  public nonisolated let id: AIProviderID
  public nonisolated let kind: AIProviderKind
  private let configuration: AIProviderConfiguration
  private let transport: any AIHTTPTransport

  public init(
    configuration: AIProviderConfiguration,
    transport: any AIHTTPTransport = URLSessionAITransport()
  ) throws {
    guard configuration.kind == .openAICompatible || configuration.kind == .openAI else {
      throw AIProviderError.invalidConfiguration("This adapter requires an OpenAI-compatible provider.")
    }
    _ = try AIEndpointPolicy.validate(configuration)
    self.configuration = configuration
    id = configuration.id
    kind = configuration.kind
    self.transport = transport
  }

  public func availability() -> AIProviderAvailability { .available }
  public func validate(credential: AIProviderCredential) async throws {
    _ = try await models(credential: credential).first
  }

  public func models(credential: AIProviderCredential) async throws -> [AIModelDescriptor] {
    let key = try ProviderSupport.credentialKey(credential)
    let base = try AIEndpointPolicy.validate(configuration)
    let request = try ProviderSupport.request(
      url: AIEndpointPolicy.appending("v1/models", to: base),
      headers: headers(key: key, credential: credential),
      timeout: configuration.requestTimeoutSeconds
    )
    let response = try await transport.data(for: request)
    try AIHTTPStatusMapper.validate(response.statusCode, headers: response.headers)
    guard let object = try ProviderSupport.decodeJSON(response.data) as? [String: Any],
      let rows = object["data"] as? [[String: Any]]
    else {
      throw AIProviderError.invalidResponse(
        "The compatible provider did not return a standard model list.")
    }
    return rows.compactMap { row in
      guard let raw = row["id"] as? String else { return nil }
      return AIModelDescriptor(
        id: AIModelID(rawValue: raw), providerID: id, displayName: raw,
        capabilities: [.streaming, .tools])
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
          let urlRequest = try ProviderSupport.request(
            url: AIEndpointPolicy.appending("v1/chat/completions", to: base),
            method: "POST",
            headers: self.headers(key: key, credential: credential),
            body: Self.body(request),
            timeout: configuration.requestTimeoutSeconds
          )
          let lines = await transport.lineStream(for: urlRequest)
          var decoder = ServerSentEventDecoder()
          var tools: [Int: ToolCallAccumulator] = [:]
          for try await element in lines {
            switch element {
            case .response(let status, let headers):
              try AIHTTPStatusMapper.validate(status, headers: headers, modelID: request.modelID)
            case .line(let line):
              if let event = decoder.consume(line: line) {
                try Self.handle(event, tools: &tools, continuation: continuation)
              }
            }
          }
          for event in decoder.finish() {
            try Self.handle(event, tools: &tools, continuation: continuation)
          }
          for (_, tool) in tools.sorted(by: { $0.key < $1.key }) {
            continuation.yield(.toolCall(try tool.completed()))
          }
          continuation.finish()
        } catch is CancellationError {
          continuation.yield(.done(.cancelled)); continuation.finish()
        } catch { continuation.finish(throwing: error) }
      }
      continuation.onTermination = { _ in task.cancel() }
    }
  }

  private func headers(key: String, credential: AIProviderCredential) -> [String: String] {
    var headers = ProviderSupport.secretHeaders(configuration: configuration, credential: credential)
    headers["Authorization"] = "Bearer \(key)"
    if configuration.kind == .openAI {
      if let organizationID = configuration.organizationID, !organizationID.isEmpty {
        headers["OpenAI-Organization"] = organizationID
      }
      if let projectID = configuration.projectID, !projectID.isEmpty {
        headers["OpenAI-Project"] = projectID
      }
    }
    return headers
  }

  private nonisolated static func body(_ request: AIRequest) -> [String: Any] {
    var messages = request.messages.map {
      ["role": $0.role.rawValue, "content": ProviderSupport.chatCompletionsContent($0)]
    }
    if let system = request.systemPrompt, !system.isEmpty {
      messages.insert(["role": "system", "content": system], at: 0)
    }
    var body: [String: Any] = [
      "model": request.modelID.rawValue, "stream": true, "messages": messages,
      "max_tokens": request.maximumOutputTokens,
      "stream_options": ["include_usage": true],
    ]
    if let temperature = request.temperature { body["temperature"] = temperature }
    if !request.tools.isEmpty {
      body["tools"] = request.tools.map {
        [
          "type": "function",
          "function": [
            "name": $0.name, "description": $0.description,
            "parameters": $0.inputSchema.foundationValue,
          ],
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
    if let error = object["error"] as? [String: Any] {
      throw AIProviderError.invalidResponse(
        error["message"] as? String ?? "The provider stopped the response with an error.")
    }
    if let usage = object["usage"] as? [String: Any] {
      continuation.yield(
        .usage(
          AIUsage(
            inputTokens: usage["prompt_tokens"] as? Int ?? 0,
            outputTokens: usage["completion_tokens"] as? Int ?? 0
          )))
    }
    guard let choice = (object["choices"] as? [[String: Any]])?.first else { return }
    let delta = choice["delta"] as? [String: Any]
    if let text = delta?["content"] as? String { continuation.yield(.textDelta(text)) }
    if let calls = delta?["tool_calls"] as? [[String: Any]] {
      for call in calls {
        let index = call["index"] as? Int ?? 0
        let function = call["function"] as? [String: Any]
        if let id = call["id"] as? String { tools[index, default: ToolCallAccumulator()].id = id }
        if let name = function?["name"] as? String {
          tools[index, default: ToolCallAccumulator()].name += name
        }
        if let arguments = function?["arguments"] as? String {
          tools[index, default: ToolCallAccumulator()].arguments += arguments
        }
      }
    }
    if let finish = choice["finish_reason"] as? String {
      continuation.yield(.done(ProviderSupport.finishReason(finish)))
    }
  }
}
