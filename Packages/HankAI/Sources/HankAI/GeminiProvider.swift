import Foundation

public actor GeminiProvider: AIProvider {
  public nonisolated let id: AIProviderID
  public nonisolated let kind: AIProviderKind = .gemini
  private let configuration: AIProviderConfiguration
  private let transport: any AIHTTPTransport

  public init(
    configuration: AIProviderConfiguration = AIProviderPresets.gemini,
    transport: any AIHTTPTransport = URLSessionAITransport()
  ) throws {
    guard configuration.kind == .gemini else {
      throw AIProviderError.invalidConfiguration("The Gemini adapter needs a Gemini configuration.")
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
      url: AIEndpointPolicy.appending("v1beta/models", to: base),
      headers: headers(key: key, credential: credential),
      timeout: configuration.requestTimeoutSeconds
    )
    let response = try await transport.data(for: request)
    try AIHTTPStatusMapper.validate(response.statusCode, headers: response.headers)
    guard let object = try ProviderSupport.decodeJSON(response.data) as? [String: Any],
      let rows = object["models"] as? [[String: Any]]
    else { throw AIProviderError.invalidResponse("Gemini returned an invalid model list.") }
    return rows.compactMap { row in
      guard var raw = row["name"] as? String else { return nil }
      raw = raw.replacingOccurrences(of: "models/", with: "")
      let methods = row["supportedGenerationMethods"] as? [String] ?? []
      guard methods.contains("generateContent") else { return nil }
      return AIModelDescriptor(
        id: AIModelID(rawValue: raw),
        providerID: id,
        displayName: row["displayName"] as? String ?? raw,
        capabilities: [.streaming, .vision, .tools, .structuredOutput, .tokenCounting],
        contextWindow: row["inputTokenLimit"] as? Int,
        maximumOutputTokens: row["outputTokenLimit"] as? Int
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
          let model = request.modelID.rawValue.replacingOccurrences(of: "models/", with: "")
          let endpoint = ProviderSupport.queryURL(
            AIEndpointPolicy.appending("v1beta/models/\(model):streamGenerateContent", to: base),
            items: [URLQueryItem(name: "alt", value: "sse")]
          )
          let urlRequest = try ProviderSupport.request(
            url: endpoint,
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
          for event in decoder.finish() {
            try Self.handle(event, continuation: continuation)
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
    headers["x-goog-api-key"] = key
    return headers
  }

  private nonisolated static func body(_ request: AIRequest) -> [String: Any] {
    var body: [String: Any] = [
      "contents": request.messages.filter { $0.role != .system }.map {
        [
          "role": $0.role == .assistant ? "model" : "user",
          "parts": ProviderSupport.geminiParts($0),
        ]
      },
      "generationConfig": [
        "maxOutputTokens": request.maximumOutputTokens,
      ],
    ]
    if let prompt = request.systemPrompt, !prompt.isEmpty {
      body["systemInstruction"] = ["parts": [["text": prompt]]]
    }
    if let temperature = request.temperature {
      var configuration = body["generationConfig"] as? [String: Any] ?? [:]
      configuration["temperature"] = temperature
      body["generationConfig"] = configuration
    }
    if !request.tools.isEmpty {
      body["tools"] = [[
        "functionDeclarations": request.tools.map {
          [
            "name": $0.name, "description": $0.description,
            "parameters": $0.inputSchema.foundationValue,
          ]
        }
      ]]
    }
    return body
  }

  private nonisolated static func handle(
    _ event: ServerSentEvent,
    continuation: AsyncThrowingStream<AIStreamEvent, any Error>.Continuation
  ) throws {
    guard let object = try ProviderSupport.streamDictionary(event) else { return }
    if let error = object["error"] as? [String: Any] {
      throw AIProviderError.invalidResponse(
        error["message"] as? String ?? "Gemini stopped the response with an error.")
    }
    if let usage = object["usageMetadata"] as? [String: Any] {
      continuation.yield(
        .usage(
          AIUsage(
            inputTokens: usage["promptTokenCount"] as? Int ?? 0,
            outputTokens: usage["candidatesTokenCount"] as? Int ?? 0,
            cachedInputTokens: usage["cachedContentTokenCount"] as? Int ?? 0
          )))
    }
    guard let candidate = (object["candidates"] as? [[String: Any]])?.first else { return }
    if let content = candidate["content"] as? [String: Any],
      let parts = content["parts"] as? [[String: Any]]
    {
      for part in parts {
        if let text = part["text"] as? String { continuation.yield(.textDelta(text)) }
        if let call = part["functionCall"] as? [String: Any], let name = call["name"] as? String {
          continuation.yield(
            .toolCall(
              AIToolCall(
                id: UUID().uuidString,
                name: name,
                arguments: try ProviderSupport.parseToolArguments(call["args"])
              )))
        }
      }
    }
    if let finish = candidate["finishReason"] as? String {
      continuation.yield(.done(ProviderSupport.finishReason(finish)))
    }
  }
}
