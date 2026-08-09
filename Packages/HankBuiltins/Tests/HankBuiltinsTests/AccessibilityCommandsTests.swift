import HankAX
import HankKernel
import Testing

@testable import HankBuiltins

@Suite struct AccessibilityCommandsTests {
  @Test func everyWindowOperationPublishesAStableAccessibilityGatedCommand() {
    let commands = WindowOperation.allCases.map(Phase3CommandFactory.windowCommand)

    #expect(commands.count == WindowOperation.allCases.count)
    #expect(Set(commands.map(\.id)).count == commands.count)
    #expect(commands.allSatisfy { $0.id.rawValue.hasPrefix("builtin.window.") })
    #expect(commands.allSatisfy { $0.requiredPermissions == [.eventPosting] })
    #expect(commands.allSatisfy { $0.actions.first?.id == WindowActionID.perform })
  }

  @Test func layoutCommandsUseThePersistentLayoutIdentifier() {
    let layout = WindowLayout(
      id: "92A70E2E-1D1B-42B3-8B29-F8ADCB85A2D0",
      name: "Writing",
      isMultiWindow: false,
      slots: [
        WindowLayoutSlot(
          id: "slot",
          frame: NormalizedWindowFrame(x: 0.05, y: 0.05, width: 0.9, height: 0.9)
        )
      ]
    )

    let command = Phase3CommandFactory.layoutCommand(layout)
    #expect(command.id == "layout.92A70E2E-1D1B-42B3-8B29-F8ADCB85A2D0")
    #expect(command.requiredPermissions == [.eventPosting])
    #expect(command.actions.map(\.id) == [
      WindowLayoutActionID.apply,
      WindowLayoutActionID.edit,
      WindowLayoutActionID.delete,
    ])
    #expect(command.actions.last?.role == .destructive)
  }

  @Test func selectionAndMenuCommandsDoNotRequestAccessAtConstructionTime() {
    let commands = Phase3CommandFactory.rootCommands()
    let menu = commands.first { $0.id == Phase3CommandFactory.menuSearchCommand.id }
    let selection = commands.first { $0.id == Phase3CommandFactory.copySelectedTextCommand.id }

    #expect(menu?.mode == .view(AccessibilityScope.menuSearch))
    #expect(menu?.requiredPermissions == [.eventPosting])
    #expect(selection?.requiredPermissions == [.eventPosting])
  }
}
