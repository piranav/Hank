import Foundation

public struct AIToolExecutionResult: Hashable, Codable, Sendable {
  public let text: String
  public let isError: Bool

  public init(text: String, isError: Bool = false) {
    self.text = text
    self.isError = isError
  }
}

public protocol AIToolHandler: Sendable {
  var descriptor: AIToolDescriptor { get }
  func execute(arguments: JSONValue) async throws -> AIToolExecutionResult
}

public protocol AIToolAuthorizer: Sendable {
  func approve(call: AIToolCall, descriptor: AIToolDescriptor) async -> Bool
}

public enum AIToolRegistryError: LocalizedError, Sendable, Equatable {
  case unknownTool(String)
  case denied(String)

  public var errorDescription: String? {
    switch self {
    case .unknownTool(let name): "The model requested an unknown tool: \(name)."
    case .denied(let name): "The \(name) tool request was not approved."
    }
  }
}

/// Tool handlers never enter command values or provider payloads. Every invocation passes
/// through an authorizer, including read-only tools that expose local data.
public actor AIToolRegistry {
  private var handlers: [String: any AIToolHandler] = [:]

  public init() {}

  public func register(_ handler: any AIToolHandler) {
    handlers[handler.descriptor.name] = handler
  }

  public func descriptors() -> [AIToolDescriptor] {
    handlers.values.map(\.descriptor).sorted { $0.name < $1.name }
  }

  public func execute(
    _ call: AIToolCall,
    authorizer: any AIToolAuthorizer
  ) async throws -> AIToolExecutionResult {
    guard let handler = handlers[call.name] else {
      throw AIToolRegistryError.unknownTool(call.name)
    }
    guard await authorizer.approve(call: call, descriptor: handler.descriptor) else {
      throw AIToolRegistryError.denied(call.name)
    }
    return try await handler.execute(arguments: call.arguments)
  }
}

public extension JSONValue {
  var objectValue: [String: JSONValue]? {
    if case .object(let value) = self { value } else { nil }
  }

  var stringValue: String? {
    if case .string(let value) = self { value } else { nil }
  }
}
