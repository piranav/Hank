import Foundation

public actor OllamaProvider: AIProvider {
  public nonisolated let id: AIProviderID
  public nonisolated let kind: AIProviderKind = .ollama
  private let configuration: AIProviderConfiguration
  private let transport: any AIHTTPTransport

  public init(
    configuration: AIProviderConfiguration = AIProviderPresets.ollama,
    transport: any AIHTTPTransport = URLSessionAITransport()
  ) throws {
    guard configuration.kind == .ollama else {
      throw AIProviderError.invalidConfiguration("The Ollama adapter needs an Ollama configuration.")
    }
    _ = try AIEndpointPolicy.validate(configuration)
    self.configuration = configuration
    id = configuration.id
    self.transport = transport
  }

  public func availability() -> AIProviderAvailability { .available }
  public func validate(credential: AIProviderCredential) async throws {
    _ = try await models(credential: credential)
  }

  public func models(credential: AIProviderCredential) async throws -> [AIModelDescriptor] {
    let base = try AIEndpointPolicy.validate(configuration)
    let request = try ProviderSupport.request(
      url: AIEndpointPolicy.appending("api/tags", to: base),
      timeout: configuration.requestTimeoutSeconds
    )
    let response = try await transport.data(for: request)
    try AIHTTPStatusMapper.validate(response.statusCode, headers: response.headers)
    guard let object = try ProviderSupport.decodeJSON(response.data) as? [String: Any],
      let rows = object["models"] as? [[String: Any]]
    else { throw AIProviderError.invalidResponse("Ollama returned an invalid model list.") }
    return rows.compactMap { row in
      guard let name = row["name"] as? String else { return nil }
      return AIModelDescriptor(
        id: AIModelID(rawValue: name), providerID: id, displayName: name,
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
          let base = try AIEndpointPolicy.validate(configuration)
          let urlRequest = try ProviderSupport.request(
            url: AIEndpointPolicy.appending("api/chat", to: base),
            method: "POST",
            body: Self.body(request),
            timeout: configuration.requestTimeoutSeconds
          )
          let lines = await transport.lineStream(for: urlRequest)
          for try await element in lines {
            switch element {
            case .response(let status, let headers):
              try AIHTTPStatusMapper.validate(status, headers: headers, modelID: request.modelID)
            case .line(let line):
              guard !line.isEmpty else { continue }
              let object = try ProviderSupport.dictionary(line)
              if let error = object["error"] as? String {
                throw AIProviderError.invalidResponse(error)
              }
              if let message = object["message"] as? [String: Any],
                let text = message["content"] as? String, !text.isEmpty
              {
                continuation.yield(.textDelta(text))
              }
              if object["done"] as? Bool == true {
                continuation.yield(
                  .usage(
                    AIUsage(
                      inputTokens: object["prompt_eval_count"] as? Int ?? 0,
                      outputTokens: object["eval_count"] as? Int ?? 0
                    )))
                continuation.yield(.done(.completed))
              }
            }
          }
          continuation.finish()
        } catch is CancellationError {
          continuation.yield(.done(.cancelled)); continuation.finish()
        } catch { continuation.finish(throwing: error) }
      }
      continuation.onTermination = { _ in task.cancel() }
    }
  }

  private nonisolated static func body(_ request: AIRequest) -> [String: Any] {
    var messages = request.messages.map {
      ["role": $0.role.rawValue, "content": ProviderSupport.stringContent($0)]
    }
    if let prompt = request.systemPrompt, !prompt.isEmpty {
      messages.insert(["role": "system", "content": prompt], at: 0)
    }
    var body: [String: Any] = [
      "model": request.modelID.rawValue, "messages": messages, "stream": true,
      "options": ["num_predict": request.maximumOutputTokens],
    ]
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
}
