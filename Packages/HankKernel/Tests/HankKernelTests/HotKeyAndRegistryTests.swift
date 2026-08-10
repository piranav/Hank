import Foundation
import Testing

@testable import HankKernel

@Suite struct HotKeyAndRegistryTests {
  @Test func hotKeyCodableRoundTripPreservesRawCodeAndModifiers() throws {
    let original = HotKey(keyCode: 12, modifiers: [.command, .option, .shift])
    let decoded = try JSONDecoder().decode(HotKey.self, from: JSONEncoder().encode(original))
    #expect(decoded == original)
  }

  @Test func registryDeduplicatesByStableCommandID() async {
    let registry = CommandRegistry()
    let original = command(id: "app.example", title: "Old")
    let replacement = command(id: "app.example", title: "New")
    await registry.replaceAll(with: [original, replacement])
    let candidates = await registry.candidates()
    #expect(candidates.count == 1)
    #expect(candidates.first?.command.title == "New")
  }

  private func command(id: CommandID, title: String) -> CommandDescriptor {
    CommandDescriptor(
      id: id,
      title: title,
      kind: .system(.openSettings),
      actions: [CommandActionDescriptor(id: "system.open-settings", title: "Open")]
    )
  }
}

private struct CaptureTestExecutor: CommandExecutor {
  func execute(
    action: CommandActionDescriptor,
    for command: CommandDescriptor
  ) async throws -> CommandExecutionResult {
    .textualOutput(CommandTextualOutput(title: command.title, text: "safe output"))
  }
}

@Test func captureOnlyRejectsCommandsThatDidNotOptIn() async throws {
  let dispatcher = CommandActionDispatcher()
  await dispatcher.register(namespace: "capture", executor: CaptureTestExecutor())
  let action = CommandActionDescriptor(id: "capture.run", title: "Run")
  let denied = CommandDescriptor(
    id: "builtin.denied", title: "Denied", kind: .utility(.init(identifier: "denied")),
    actions: [action])
  await #expect(throws: CommandExecutionError.self) {
    try await dispatcher.execute(CommandInvocation(command: denied, action: action, mode: .captureOnly))
  }
  let allowed = CommandDescriptor(
    id: "builtin.allowed", title: "Allowed", exposesTextualOutput: true,
    kind: .utility(.init(identifier: "allowed")), actions: [action])
  let result = try await dispatcher.execute(
    CommandInvocation(command: allowed, action: action, mode: .captureOnly))
  #expect(result == .textualOutput(.init(title: "Allowed", text: "safe output")))
}
