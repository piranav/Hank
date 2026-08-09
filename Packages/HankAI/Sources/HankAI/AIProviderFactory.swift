import Foundation

public enum AIProviderFactory {
  public static func make(
    configuration: AIProviderConfiguration,
    transport: (any AIHTTPTransport)? = nil
  ) throws -> any AIProvider {
    let transport = transport ?? URLSessionAITransport()
    switch configuration.kind {
    case .appleOnDevice:
      return try AppleFoundationModelProvider(configuration: configuration)
    case .anthropic:
      return try AnthropicProvider(configuration: configuration, transport: transport)
    case .openAI:
      return try OpenAIResponsesProvider(configuration: configuration, transport: transport)
    case .gemini:
      return try GeminiProvider(configuration: configuration, transport: transport)
    case .openAICompatible:
      return try OpenAICompatibleProvider(configuration: configuration, transport: transport)
    case .ollama:
      return try OllamaProvider(configuration: configuration, transport: transport)
    }
  }
}
