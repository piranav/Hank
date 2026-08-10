import Foundation

enum ProviderSupport {
  static func credentialKey(_ credential: AIProviderCredential) throws -> String {
    guard let key = credential.apiKey?.trimmingCharacters(in: .whitespacesAndNewlines),
      !key.isEmpty
    else { throw AIProviderError.missingCredential }
    return key
  }

  static func request(
    url: URL,
    method: String = "GET",
    headers: [String: String] = [:],
    body: Any? = nil,
    timeout: Double
  ) throws -> URLRequest {
    var request = URLRequest(url: url, timeoutInterval: max(5, timeout))
    request.httpMethod = method
    request.setValue("application/json", forHTTPHeaderField: "Accept")
    for (name, value) in headers { request.setValue(value, forHTTPHeaderField: name) }
    if let body {
      guard JSONSerialization.isValidJSONObject(body) else {
        throw AIProviderError.invalidConfiguration("The provider request could not be encoded.")
      }
      request.httpBody = try JSONSerialization.data(withJSONObject: body)
      request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    }
    return request
  }

  static func decodeJSON(_ data: Data) throws -> Any {
    do { return try JSONSerialization.jsonObject(with: data) } catch {
      throw AIProviderError.invalidResponse("The provider returned malformed JSON.")
    }
  }

  static func dictionary(_ data: String) throws -> [String: Any] {
    guard let bytes = data.data(using: .utf8),
      let object = try decodeJSON(bytes) as? [String: Any]
    else { throw AIProviderError.invalidResponse("The provider returned malformed JSON.") }
    return object
  }

  /// Decodes an SSE payload while accepting the non-JSON control frames used by
  /// OpenAI and several compatible gateways to terminate or keep a stream alive.
  static func streamDictionary(_ event: ServerSentEvent) throws -> [String: Any]? {
    let payload = event.data.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !payload.isEmpty else { return nil }

    if payload.caseInsensitiveCompare("[DONE]") == .orderedSame
      || payload.caseInsensitiveCompare("DONE") == .orderedSame
    {
      return nil
    }

    if let bytes = payload.data(using: .utf8),
      let object = try? JSONSerialization.jsonObject(with: bytes) as? [String: Any]
    {
      return object
    }

    let controlEvent = event.event?.trimmingCharacters(in: .whitespacesAndNewlines)
      .lowercased()
    if controlEvent == "ping" || controlEvent == "keepalive" || controlEvent == "heartbeat" {
      return nil
    }

    throw AIProviderError.invalidResponse(
      "The provider returned an unrecognized streaming frame.")
  }

  static func textBlocks(_ message: AIMessage) -> [[String: Any]] {
    message.content.compactMap { part in
      switch part {
      case .text(let text):
        ["type": "text", "text": text]
      case .image(let data, let mediaType, _):
        [
          "type": "image",
          "source": [
            "type": "base64", "media_type": mediaType,
            "data": data.base64EncodedString(),
          ],
        ]
      case .document(let data, let mediaType, _):
        [
          "type": "document",
          "source": [
            "type": "base64", "media_type": mediaType,
            "data": data.base64EncodedString(),
          ],
        ]
      case .fileReference:
        nil
      }
    }
  }

  static func stringContent(_ message: AIMessage) -> String {
    message.content.compactMap { part -> String? in
      switch part {
      case .text(let text): text
      case .image(_, _, let name): name.map { "[Image: \($0)]" } ?? "[Image]"
      case .document(_, _, let name): name.map { "[Document: \($0)]" } ?? "[Document]"
      case .fileReference(let url): "[File: \(url.lastPathComponent)]"
      }
    }.joined(separator: "\n")
  }

  static func responsesContent(_ message: AIMessage) -> [[String: Any]] {
    message.content.compactMap { part in
      switch part {
      case .text(let text):
        ["type": message.role == .assistant ? "output_text" : "input_text", "text": text]
      case .image(let data, let mediaType, _):
        [
          "type": "input_image",
          "image_url": "data:\(mediaType);base64,\(data.base64EncodedString())",
        ]
      case .document(let data, let mediaType, let name):
        [
          "type": "input_file",
          "filename": name ?? "document",
          "file_data": "data:\(mediaType);base64,\(data.base64EncodedString())",
        ]
      case .fileReference:
        nil
      }
    }
  }

  static func chatCompletionsContent(_ message: AIMessage) -> Any {
    if message.content.allSatisfy({ if case .text = $0 { true } else { false } }) {
      return stringContent(message)
    }
    return message.content.compactMap { part -> [String: Any]? in
      switch part {
      case .text(let text): ["type": "text", "text": text]
      case .image(let data, let mediaType, _):
        [
          "type": "image_url",
          "image_url": ["url": "data:\(mediaType);base64,\(data.base64EncodedString())"],
        ]
      case .document(_, _, let name):
        ["type": "text", "text": name.map { "[Document: \($0)]" } ?? "[Document]"]
      case .fileReference(let url):
        ["type": "text", "text": "[File: \(url.lastPathComponent)]"]
      }
    }
  }

  static func geminiParts(_ message: AIMessage) -> [[String: Any]] {
    message.content.compactMap { part in
      switch part {
      case .text(let text): ["text": text]
      case .image(let data, let mediaType, _), .document(let data, let mediaType, _):
        ["inlineData": ["mimeType": mediaType, "data": data.base64EncodedString()]]
      case .fileReference(let url): ["text": "[File: \(url.lastPathComponent)]"]
      }
    }
  }

  static func secretHeaders(
    configuration: AIProviderConfiguration,
    credential: AIProviderCredential
  ) -> [String: String] {
    var output = configuration.nonSecretHeaders
    let allowed = Set(configuration.secretHeaderNames.map { $0.lowercased() })
    for (name, value) in credential.secretHeaders where allowed.contains(name.lowercased()) {
      output[name] = value
    }
    return output
  }

  static func queryURL(_ url: URL, items: [URLQueryItem]) -> URL {
    var components = URLComponents(url: url, resolvingAgainstBaseURL: false)
    let existingItems = components?.queryItems ?? []
    components?.queryItems = existingItems + items
    return components?.url ?? url
  }

  static func parseToolArguments(_ value: Any?) throws -> JSONValue {
    if let dictionary = value as? [String: Any] { return try JSONValue(any: dictionary) }
    if let string = value as? String, let data = string.data(using: .utf8),
      let object = try? JSONSerialization.jsonObject(with: data)
    {
      return try JSONValue(any: object)
    }
    return .object([:])
  }

  static func finishReason(_ raw: String?) -> AIFinishReason {
    switch raw?.lowercased() {
    case "end_turn", "stop", "completed": .completed
    case "max_tokens", "length": .length
    case "tool_use", "tool_calls": .toolUse
    case "refusal", "content_filter", "safety": .refused
    case "cancelled": .cancelled
    case "error", "failed": .failed
    default: .unknown
    }
  }
}

struct ToolCallAccumulator: Sendable {
  var id = ""
  var name = ""
  var arguments = ""

  func completed() throws -> AIToolCall {
    AIToolCall(
      id: id.isEmpty ? UUID().uuidString : id,
      name: name,
      arguments: try ProviderSupport.parseToolArguments(arguments)
    )
  }
}
