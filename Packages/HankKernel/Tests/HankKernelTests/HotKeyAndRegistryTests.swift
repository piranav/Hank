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
