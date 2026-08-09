import AppKit
import HankKernel
import Testing

@testable import HankWindowing

@Suite struct CommandHotKeyCenterTests {
  @Test func duplicateBindingsAreRejectedBeforeRegistration() {
    let center = CommandHotKeyCenter()
    #expect(throws: CommandHotKeyError.self) {
      try center.replace(
        bindings: ["one": .optionSpace, "two": .optionSpace],
        callback: { _ in }
      )
    }
  }

  @Test @MainActor func launcherPanelIsStructurallyBorderless() {
    let panel = CommandPanel()
    #expect(!panel.styleMask.contains(.titled))
    #expect(panel.standardWindowButton(.closeButton) == nil)
    #expect(panel.standardWindowButton(.miniaturizeButton) == nil)
    #expect(panel.standardWindowButton(.zoomButton) == nil)
    #expect(panel.canBecomeKey)
    #expect(!panel.canBecomeMain)
  }

  @Test @MainActor func automaticDismissCanBeSuspendedForStreamingContent() {
    let presenter = PanelPresenter(panel: CommandPanel())
    #expect(!presenter.isAutomaticDismissSuspended)
    presenter.suspendAutomaticDismiss()
    presenter.suspendAutomaticDismiss()
    #expect(presenter.isAutomaticDismissSuspended)
    presenter.resumeAutomaticDismiss()
    #expect(presenter.isAutomaticDismissSuspended)
    presenter.resumeAutomaticDismiss()
    #expect(!presenter.isAutomaticDismissSuspended)
  }
}
