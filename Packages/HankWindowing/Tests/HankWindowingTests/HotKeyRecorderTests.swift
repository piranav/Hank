import HankKernel
import Testing

@testable import HankWindowing

@MainActor
@Suite struct HotKeyRecorderTests {
  @Test func defaultShortcutIsAllowed() {
    #expect(HotKeyRecorderView.isAllowed(.optionSpace))
    #expect(HotKeyRecorderView.displayString(for: .optionSpace) == "⌥Space")
  }

  @Test func unmodifiedAndReservedShortcutsAreRejected() {
    #expect(!HotKeyRecorderView.isAllowed(HotKey(keyCode: 12, modifiers: [])))
    #expect(!HotKeyRecorderView.isAllowed(HotKey(keyCode: 49, modifiers: .command)))
    #expect(!HotKeyRecorderView.isAllowed(HotKey(keyCode: 53, modifiers: [.command, .option])))
  }
}
