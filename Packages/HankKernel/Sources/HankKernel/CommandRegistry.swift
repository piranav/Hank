import Foundation

public actor CommandRegistry {
  private var commandsByID: [CommandID: CommandDescriptor] = [:]

  public init() {}

  public func replaceAll(with commands: [CommandDescriptor]) {
    commandsByID = Dictionary(
      commands.map { ($0.id, $0) }, uniquingKeysWith: { _, newest in newest })
  }

  public func upsert(_ commands: [CommandDescriptor]) {
    for command in commands {
      commandsByID[command.id] = command
    }
  }

  public func remove(ids: some Sequence<CommandID>) {
    for id in ids {
      commandsByID.removeValue(forKey: id)
    }
  }

  public func command(id: CommandID) -> CommandDescriptor? {
    commandsByID[id]
  }

  public func candidates() -> [SearchCandidate] {
    commandsByID.values
      .sorted { lhs, rhs in
        lhs.title.localizedStandardCompare(rhs.title) == .orderedAscending
      }
      .map(SearchCandidate.init)
  }
}

public actor CommandProviderRegistry {
  private var providersByID: [ProviderID: any CommandProvider] = [:]
  private var providerIDsByScope: [CommandScopeID: [ProviderID]] = [:]

  public init() {}

  public func register(_ provider: any CommandProvider) {
    unregister(id: provider.id)
    providersByID[provider.id] = provider
    for scope in provider.scopes {
      providerIDsByScope[scope, default: []].append(provider.id)
    }
  }

  public func unregister(id: ProviderID) {
    providersByID.removeValue(forKey: id)
    for scope in providerIDsByScope.keys {
      providerIDsByScope[scope]?.removeAll { $0 == id }
    }
  }

  public func providers(for scope: CommandScopeID) -> [any CommandProvider] {
    providerIDsByScope[scope, default: []].compactMap { providersByID[$0] }
  }

  public func rootCommands() async -> [CommandDescriptor] {
    var commands: [CommandDescriptor] = []
    for provider in providersByID.values {
      commands.append(contentsOf: await provider.rootCommands())
    }
    return commands
  }
}

public actor CommandActionDispatcher {
  private var executors: [String: any CommandExecutor] = [:]

  public init() {}

  public func register(namespace: String, executor: any CommandExecutor) {
    executors[namespace] = executor
  }

  public func execute(
    action: CommandActionDescriptor,
    for command: CommandDescriptor
  ) async throws -> CommandExecutionResult {
    guard let executor = executors[action.id.namespace] else {
      throw CommandExecutionError.missingExecutor(action.id.namespace)
    }
    return try await executor.execute(action: action, for: command)
  }

  public func execute(_ invocation: CommandInvocation) async throws -> CommandExecutionResult {
    if invocation.mode == .captureOnly {
      guard invocation.command.exposesTextualOutput,
        invocation.action.role != .destructive
      else {
        throw CommandExecutionError.actionFailed(
          "This command does not expose safe text output to AI.")
      }
    }
    let result = try await execute(action: invocation.action, for: invocation.command)
    if invocation.mode == .captureOnly, case .textualOutput = result {
      return result
    }
    if invocation.mode == .captureOnly {
      throw CommandExecutionError.actionFailed(
        "The command did not return capture-only text output.")
    }
    return result
  }
}
