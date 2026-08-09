import Foundation

public struct AIProviderID: RawRepresentable, Hashable, Codable, Sendable,
  ExpressibleByStringLiteral
{
  public let rawValue: String
  public init(rawValue: String) { self.rawValue = rawValue }
  public init(stringLiteral value: String) { rawValue = value }
}

public struct AIModelID: RawRepresentable, Hashable, Codable, Sendable,
  ExpressibleByStringLiteral
{
  public let rawValue: String
  public init(rawValue: String) { self.rawValue = rawValue }
  public init(stringLiteral value: String) { rawValue = value }
}

public enum AIProviderKind: String, CaseIterable, Codable, Sendable {
  case appleOnDevice
  case anthropic
  case openAI
  case gemini
  case openAICompatible
  case ollama

  public var requiresAPIKey: Bool {
    switch self {
    case .appleOnDevice, .ollama: false
    default: true
    }
  }
}

public enum AIAPIStyle: String, CaseIterable, Hashable, Codable, Sendable {
  case automatic
  case responses
  case chatCompletions
}

public enum AIProxyKind: String, CaseIterable, Hashable, Codable, Sendable {
  case http
  case https
  case socks5
}

public struct AIProxyConfiguration: Hashable, Codable, Sendable {
  public var isEnabled: Bool
  public var kind: AIProxyKind
  public var host: String
  public var port: Int
  public var username: String?

  public init(
    isEnabled: Bool = false,
    kind: AIProxyKind = .https,
    host: String,
    port: Int,
    username: String? = nil
  ) {
    self.isEnabled = isEnabled
    self.kind = kind
    self.host = host
    self.port = port
    self.username = username
  }
}

public struct AIProviderConfiguration: Identifiable, Hashable, Codable, Sendable {
  public let id: AIProviderID
  public var kind: AIProviderKind
  public var displayName: String
  public var baseURL: URL
  public var isEnabled: Bool
  public var defaultModelID: AIModelID?
  public var organizationID: String?
  public var projectID: String?
  public var secretHeaderNames: [String]
  public var requestTimeoutSeconds: Double
  public var allowsInsecureHTTP: Bool
  public var apiStyle: AIAPIStyle
  public var nonSecretHeaders: [String: String]
  public var proxy: AIProxyConfiguration?

  public init(
    id: AIProviderID,
    kind: AIProviderKind,
    displayName: String,
    baseURL: URL,
    isEnabled: Bool = false,
    defaultModelID: AIModelID? = nil,
    organizationID: String? = nil,
    projectID: String? = nil,
    secretHeaderNames: [String] = [],
    requestTimeoutSeconds: Double = 60,
    allowsInsecureHTTP: Bool = false,
    apiStyle: AIAPIStyle = .automatic,
    nonSecretHeaders: [String: String] = [:],
    proxy: AIProxyConfiguration? = nil
  ) {
    self.id = id
    self.kind = kind
    self.displayName = displayName
    self.baseURL = baseURL
    self.isEnabled = isEnabled
    self.defaultModelID = defaultModelID
    self.organizationID = organizationID
    self.projectID = projectID
    self.secretHeaderNames = secretHeaderNames
    self.requestTimeoutSeconds = requestTimeoutSeconds
    self.allowsInsecureHTTP = allowsInsecureHTTP
    self.apiStyle = apiStyle
    self.nonSecretHeaders = nonSecretHeaders
    self.proxy = proxy
  }
}

public enum AIModelCapability: String, CaseIterable, Hashable, Codable, Sendable {
  case streaming
  case vision
  case pdfInput
  case tools
  case structuredOutput
  case tokenCounting
}

public struct AIModelDescriptor: Identifiable, Hashable, Codable, Sendable {
  public let id: AIModelID
  public let providerID: AIProviderID
  public let displayName: String
  public let capabilities: Set<AIModelCapability>
  public let contextWindow: Int?
  public let maximumOutputTokens: Int?
  public let inputPricePerMillionTokens: Decimal?
  public let outputPricePerMillionTokens: Decimal?
  public let pricingAsOf: Date?

  public init(
    id: AIModelID,
    providerID: AIProviderID,
    displayName: String,
    capabilities: Set<AIModelCapability> = [.streaming],
    contextWindow: Int? = nil,
    maximumOutputTokens: Int? = nil,
    inputPricePerMillionTokens: Decimal? = nil,
    outputPricePerMillionTokens: Decimal? = nil,
    pricingAsOf: Date? = nil
  ) {
    self.id = id
    self.providerID = providerID
    self.displayName = displayName
    self.capabilities = capabilities
    self.contextWindow = contextWindow
    self.maximumOutputTokens = maximumOutputTokens
    self.inputPricePerMillionTokens = inputPricePerMillionTokens
    self.outputPricePerMillionTokens = outputPricePerMillionTokens
    self.pricingAsOf = pricingAsOf
  }
}

public enum AIRole: String, Hashable, Codable, Sendable {
  case system
  case user
  case assistant
  case tool
}

public enum AIContentPart: Hashable, Codable, Sendable {
  case text(String)
  case image(data: Data, mediaType: String, name: String?)
  case document(data: Data, mediaType: String, name: String?)
  case fileReference(URL)

  public var text: String? {
    if case .text(let value) = self { value } else { nil }
  }
}

public struct AIMessage: Identifiable, Hashable, Codable, Sendable {
  public let id: UUID
  public let role: AIRole
  public var content: [AIContentPart]
  public let createdAt: Date

  public init(
    id: UUID = UUID(),
    role: AIRole,
    content: [AIContentPart],
    createdAt: Date = Date()
  ) {
    self.id = id
    self.role = role
    self.content = content
    self.createdAt = createdAt
  }

  public init(id: UUID = UUID(), role: AIRole, text: String, createdAt: Date = Date()) {
    self.init(id: id, role: role, content: [.text(text)], createdAt: createdAt)
  }

  public var plainText: String {
    content.compactMap(\.text).joined(separator: "\n")
  }
}

public enum JSONValue: Hashable, Codable, Sendable {
  case object([String: JSONValue])
  case array([JSONValue])
  case string(String)
  case number(Double)
  case bool(Bool)
  case null

  public init(any value: Any) throws {
    switch value {
    case let value as [String: Any]:
      self = .object(try value.mapValues(JSONValue.init(any:)))
    case let value as [Any]:
      self = .array(try value.map(JSONValue.init(any:)))
    case let value as String:
      self = .string(value)
    case let value as NSNumber:
      self = CFGetTypeID(value) == CFBooleanGetTypeID()
        ? .bool(value.boolValue) : .number(value.doubleValue)
    case is NSNull:
      self = .null
    default:
      throw AIProviderError.invalidResponse("The provider returned unsupported JSON.")
    }
  }

  public var foundationValue: Any {
    switch self {
    case .object(let value): value.mapValues(\.foundationValue)
    case .array(let value): value.map(\.foundationValue)
    case .string(let value): value
    case .number(let value): value
    case .bool(let value): value
    case .null: NSNull()
    }
  }
}

public struct AIToolDescriptor: Identifiable, Hashable, Codable, Sendable {
  public let id: String
  public let name: String
  public let description: String
  public let inputSchema: JSONValue
  public let mutatesState: Bool
  public let exposesLocalData: Bool

  public init(
    id: String,
    name: String,
    description: String,
    inputSchema: JSONValue,
    mutatesState: Bool = false,
    exposesLocalData: Bool = false
  ) {
    self.id = id
    self.name = name
    self.description = description
    self.inputSchema = inputSchema
    self.mutatesState = mutatesState
    self.exposesLocalData = exposesLocalData
  }
}

public struct AIToolCall: Identifiable, Hashable, Codable, Sendable {
  public let id: String
  public let name: String
  public let arguments: JSONValue

  public init(id: String, name: String, arguments: JSONValue) {
    self.id = id
    self.name = name
    self.arguments = arguments
  }
}

public struct AIRequest: Hashable, Codable, Sendable {
  public let conversationID: UUID?
  public let modelID: AIModelID
  public let messages: [AIMessage]
  public let systemPrompt: String?
  public let temperature: Double?
  public let maximumOutputTokens: Int
  public let tools: [AIToolDescriptor]

  public init(
    conversationID: UUID? = nil,
    modelID: AIModelID,
    messages: [AIMessage],
    systemPrompt: String? = nil,
    temperature: Double? = nil,
    maximumOutputTokens: Int = 2_048,
    tools: [AIToolDescriptor] = []
  ) {
    self.conversationID = conversationID
    self.modelID = modelID
    self.messages = messages
    self.systemPrompt = systemPrompt
    self.temperature = temperature
    self.maximumOutputTokens = maximumOutputTokens
    self.tools = tools
  }
}

public struct AIUsage: Hashable, Codable, Sendable {
  public let inputTokens: Int
  public let outputTokens: Int
  public let cachedInputTokens: Int

  public init(inputTokens: Int = 0, outputTokens: Int = 0, cachedInputTokens: Int = 0) {
    self.inputTokens = inputTokens
    self.outputTokens = outputTokens
    self.cachedInputTokens = cachedInputTokens
  }

  public func merging(_ update: AIUsage) -> AIUsage {
    AIUsage(
      inputTokens: max(inputTokens, update.inputTokens),
      outputTokens: max(outputTokens, update.outputTokens),
      cachedInputTokens: max(cachedInputTokens, update.cachedInputTokens)
    )
  }
}

public enum AIFinishReason: String, Hashable, Codable, Sendable {
  case completed
  case length
  case toolUse
  case cancelled
  case refused
  case failed
  case unknown
}

public enum AIStreamEvent: Hashable, Sendable {
  case textDelta(String)
  case toolCall(AIToolCall)
  case usage(AIUsage)
  case providerNotice(String)
  case done(AIFinishReason)
}

public enum AIProviderAvailability: Hashable, Sendable {
  case available
  case unavailable(String)
}

/// Intentionally neither Codable nor printable. It exists only long enough to authorize
/// a provider request and must never enter persistence or diagnostics.
public struct AIProviderCredential: Sendable {
  public let apiKey: String?
  public let secretHeaders: [String: String]
  public let proxyPassword: String?

  public init(
    apiKey: String? = nil,
    secretHeaders: [String: String] = [:],
    proxyPassword: String? = nil
  ) {
    self.apiKey = apiKey
    self.secretHeaders = secretHeaders
    self.proxyPassword = proxyPassword
  }
}
