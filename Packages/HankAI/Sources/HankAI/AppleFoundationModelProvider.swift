import Foundation
import FoundationModels

public actor AppleFoundationModelProvider: AIProvider {
  public nonisolated let id: AIProviderID
  public nonisolated let kind: AIProviderKind = .appleOnDevice
  private let configuration: AIProviderConfiguration

  public init(configuration: AIProviderConfiguration = AIProviderPresets.apple) throws {
    guard configuration.kind == .appleOnDevice else {
      throw AIProviderError.invalidConfiguration("The Apple adapter must remain on-device.")
    }
    _ = try AIEndpointPolicy.validate(configuration)
    self.configuration = configuration
    id = configuration.id
  }

  public func availability() -> AIProviderAvailability {
    switch SystemLanguageModel.default.availability {
    case .available: .available
    case .unavailable(.deviceNotEligible):
      .unavailable("This Mac is not eligible for Apple Intelligence.")
    case .unavailable(.appleIntelligenceNotEnabled):
      .unavailable("Enable Apple Intelligence in System Settings.")
    case .unavailable(.modelNotReady):
      .unavailable("The on-device model is still downloading or not ready.")
    case .unavailable:
      .unavailable("The on-device model is unavailable for an unknown reason.")
    }
  }

  public func validate(credential: AIProviderCredential) async throws {
    guard case .available = availability() else {
      if case .unavailable(let reason) = availability() { throw AIProviderError.unavailable(reason) }
      return
    }
  }

  public func models(credential: AIProviderCredential) async throws -> [AIModelDescriptor] {
    try await validate(credential: credential)
    let model = SystemLanguageModel.default
    return [
      AIModelDescriptor(
        id: "apple.system.default",
        providerID: id,
        displayName: "Apple On-device Model",
        capabilities: [.streaming, .tools, .structuredOutput, .tokenCounting],
        contextWindow: model.contextSize
      )
    ]
  }

  public func stream(
    _ request: AIRequest,
    credential: AIProviderCredential
  ) -> AsyncThrowingStream<AIStreamEvent, any Error> {
    AsyncThrowingStream { continuation in
      let task = Task {
        do {
          try await self.validate(credential: credential)
          let prompt = Self.prompt(request)
          let session = LanguageModelSession(instructions: request.systemPrompt)
          var previous = ""
          for try await snapshot in session.streamResponse(to: prompt) {
            try Task.checkCancellation()
            let cumulative = snapshot.content
            let delta = cumulative.hasPrefix(previous)
              ? String(cumulative.dropFirst(previous.count)) : cumulative
            previous = cumulative
            if !delta.isEmpty { continuation.yield(.textDelta(delta)) }
          }
          continuation.yield(.done(.completed))
          continuation.finish()
        } catch is CancellationError {
          continuation.yield(.done(.cancelled)); continuation.finish()
        } catch {
          continuation.finish(throwing: AIProviderError.unavailable(error.localizedDescription))
        }
      }
      continuation.onTermination = { _ in task.cancel() }
    }
  }

  private nonisolated static func prompt(_ request: AIRequest) -> String {
    request.messages.map { message in
      let role = message.role.rawValue.capitalized
      return "\(role): \(ProviderSupport.stringContent(message))"
    }.joined(separator: "\n\n")
  }
}
