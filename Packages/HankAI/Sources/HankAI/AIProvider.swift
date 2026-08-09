import Foundation

public enum AIProviderError: LocalizedError, Sendable, Equatable {
  case invalidConfiguration(String)
  case missingCredential
  case unavailable(String)
  case unauthorized
  case rateLimited(retryAfterSeconds: Int?)
  case overloaded
  case modelUnavailable(String)
  case contextWindowExceeded
  case invalidResponse(String)
  case transport(String)

  public var errorDescription: String? {
    switch self {
    case .invalidConfiguration(let message): message
    case .missingCredential: "This provider needs an API key."
    case .unavailable(let message): message
    case .unauthorized: "The provider rejected this credential."
    case .rateLimited(let seconds):
      seconds.map { "The provider rate limit was reached. Try again in \($0) seconds." }
        ?? "The provider rate limit was reached."
    case .overloaded: "The provider is temporarily overloaded."
    case .modelUnavailable(let model): "The model “\(model)” is unavailable."
    case .contextWindowExceeded: "This request exceeds the model’s context window."
    case .invalidResponse(let message): message
    case .transport(let message): message
    }
  }
}

public protocol AIProvider: Sendable {
  var id: AIProviderID { get }
  var kind: AIProviderKind { get }
  func availability() async -> AIProviderAvailability
  func validate(credential: AIProviderCredential) async throws
  func models(credential: AIProviderCredential) async throws -> [AIModelDescriptor]
  func stream(
    _ request: AIRequest,
    credential: AIProviderCredential
  ) async -> AsyncThrowingStream<AIStreamEvent, any Error>
}

public actor AIProviderRegistry {
  private var providers: [AIProviderID: any AIProvider] = [:]

  public init() {}

  public func register(_ provider: any AIProvider) {
    providers[provider.id] = provider
  }

  public func unregister(_ id: AIProviderID) { providers[id] = nil }
  public func provider(id: AIProviderID) -> (any AIProvider)? { providers[id] }
  public func allProviderIDs() -> [AIProviderID] {
    providers.keys.sorted { $0.rawValue < $1.rawValue }
  }
}

public enum AIProviderPresets {
  public static let apple = AIProviderConfiguration(
    id: "apple.on-device",
    kind: .appleOnDevice,
    displayName: "On-device (Apple)",
    baseURL: URL(string: "hank-local://foundation-model")!,
    isEnabled: true,
    defaultModelID: "apple.system.default"
  )

  public static let anthropic = AIProviderConfiguration(
    id: "anthropic",
    kind: .anthropic,
    displayName: "Anthropic Claude",
    baseURL: URL(string: "https://api.anthropic.com")!
  )

  public static let openAI = AIProviderConfiguration(
    id: "openai",
    kind: .openAI,
    displayName: "OpenAI",
    baseURL: URL(string: "https://api.openai.com")!
  )

  public static let gemini = AIProviderConfiguration(
    id: "gemini",
    kind: .gemini,
    displayName: "Google Gemini",
    baseURL: URL(string: "https://generativelanguage.googleapis.com")!
  )

  public static let ollama = AIProviderConfiguration(
    id: "ollama",
    kind: .ollama,
    displayName: "Ollama",
    baseURL: URL(string: "http://127.0.0.1:11434")!,
    allowsInsecureHTTP: true
  )

  public static let externalCompatible: [(String, String, String)] = [
    ("openrouter", "OpenRouter", "https://openrouter.ai/api"),
    ("groq", "Groq", "https://api.groq.com/openai"),
    ("mistral", "Mistral", "https://api.mistral.ai"),
    ("xai", "xAI", "https://api.x.ai"),
    ("deepseek", "DeepSeek", "https://api.deepseek.com"),
    ("together", "Together", "https://api.together.xyz"),
    ("fireworks", "Fireworks", "https://api.fireworks.ai/inference"),
  ]

  public static var defaults: [AIProviderConfiguration] {
    [apple, anthropic, openAI, gemini, ollama]
      + externalCompatible.compactMap { id, name, url in
        guard let baseURL = URL(string: url) else { return nil }
        return AIProviderConfiguration(
          id: AIProviderID(rawValue: id),
          kind: .openAICompatible,
          displayName: name,
          baseURL: baseURL
        )
      }
  }
}
