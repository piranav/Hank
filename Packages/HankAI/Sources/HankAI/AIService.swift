import Foundation
import HankSecrets

public actor AIService {
  private let vault: any CredentialVault
  private var providers: [AIProviderID: any AIProvider] = [:]
  private var configurations: [AIProviderID: AIProviderConfiguration] = [:]

  public init(vault: any CredentialVault) {
    self.vault = vault
  }

  public func register(
    _ provider: any AIProvider,
    configuration: AIProviderConfiguration
  ) {
    providers[configuration.id] = provider
    configurations[configuration.id] = configuration
  }

  public func unregister(_ id: AIProviderID) {
    providers[id] = nil
    configurations[id] = nil
  }

  public func configuration(id: AIProviderID) -> AIProviderConfiguration? {
    configurations[id]
  }

  public func configurationsList() -> [AIProviderConfiguration] {
    configurations.values.sorted {
      $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending
    }
  }

  public func setAPIKey(_ value: String?, providerID: AIProviderID) async throws {
    let id = Self.apiKeyID(providerID)
    let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    if trimmed.isEmpty { try await vault.remove(id) } else { try await vault.set(trimmed, for: id) }
  }

  public func hasAPIKey(providerID: AIProviderID) async throws -> Bool {
    try await vault.contains(Self.apiKeyID(providerID))
  }

  public func setSecretHeader(
    _ value: String?,
    name: String,
    providerID: AIProviderID
  ) async throws {
    let id = Self.headerID(providerID, name: name)
    let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    if trimmed.isEmpty { try await vault.remove(id) } else { try await vault.set(trimmed, for: id) }
  }

  public func validate(providerID: AIProviderID) async throws {
    let (provider, configuration) = try registered(providerID)
    try await provider.validate(credential: try await credential(for: configuration))
  }

  public func models(providerID: AIProviderID) async throws -> [AIModelDescriptor] {
    let (provider, configuration) = try registered(providerID)
    return try await provider.models(credential: try await credential(for: configuration))
  }

  public func availability(providerID: AIProviderID) async -> AIProviderAvailability {
    guard let provider = providers[providerID] else {
      return .unavailable("The provider is not registered.")
    }
    return await provider.availability()
  }

  public func stream(
    _ request: AIRequest,
    providerID: AIProviderID
  ) async throws -> AsyncThrowingStream<AIStreamEvent, any Error> {
    let (provider, configuration) = try registered(providerID)
    return await provider.stream(request, credential: try await credential(for: configuration))
  }

  private func credential(
    for configuration: AIProviderConfiguration
  ) async throws -> AIProviderCredential {
    let apiKey = try await vault.value(for: Self.apiKeyID(configuration.id))
    var headers: [String: String] = [:]
    for name in configuration.secretHeaderNames {
      if let value = try await vault.value(for: Self.headerID(configuration.id, name: name)) {
        headers[name] = value
      }
    }
    return AIProviderCredential(apiKey: apiKey, secretHeaders: headers)
  }

  private func registered(
    _ id: AIProviderID
  ) throws -> (any AIProvider, AIProviderConfiguration) {
    guard let provider = providers[id], let configuration = configurations[id] else {
      throw AIProviderError.invalidConfiguration("The selected provider is not configured.")
    }
    guard configuration.isEnabled else {
      throw AIProviderError.unavailable("The selected provider is disabled.")
    }
    return (provider, configuration)
  }

  private nonisolated static func apiKeyID(_ providerID: AIProviderID) -> SecretID {
    SecretID(rawValue: "provider.\(providerID.rawValue).api-key")
  }

  private nonisolated static func headerID(
    _ providerID: AIProviderID,
    name: String
  ) -> SecretID {
    let normalized = name.lowercased().filter { $0.isLetter || $0.isNumber || $0 == "-" }
    return SecretID(rawValue: "provider.\(providerID.rawValue).header.\(normalized)")
  }
}
