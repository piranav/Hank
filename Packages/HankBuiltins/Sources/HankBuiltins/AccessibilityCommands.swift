import Foundation
import HankAX
import HankKernel

public enum AccessibilityScope {
  public static let menuSearch: CommandScopeID = "accessibility.menu-search"
}

public enum WindowActionID {
  public static let perform: CommandActionID = "window.perform"
}

public enum WindowLayoutActionID {
  public static let apply: CommandActionID = "layout.apply"
  public static let edit: CommandActionID = "layout.edit"
  public static let delete: CommandActionID = "layout.delete"
}

public enum MenuActionID {
  public static let press: CommandActionID = "menu.press"
}

public enum SelectionActionID {
  public static let copy: CommandActionID = "selection.copy"
}

public enum Phase3CommandFactory {
  public static func rootCommands(layouts: [WindowLayout] = []) -> [CommandDescriptor] {
    [menuSearchCommand, copySelectedTextCommand]
      + WindowOperation.allCases.map(windowCommand)
      + layouts.map(layoutCommand)
  }

  public static let menuSearchCommand = CommandDescriptor(
    id: "builtin.accessibility.menu-search",
    title: "Search Menu Bar",
    subtitle: "Find and run commands from the current application",
    icon: .systemSymbol("menubar.rectangle"),
    keywords: ["menu", "commands", "current app", "actions"],
    mode: .view(AccessibilityScope.menuSearch),
    requiredPermissions: [.eventPosting],
    kind: .scope(AccessibilityScope.menuSearch),
    actions: [CommandActionDescriptor(id: ScopeActionID.open, title: "Open", shortcutHint: "↩")]
  )

  public static let copySelectedTextCommand = CommandDescriptor(
    id: "builtin.accessibility.copy-selection",
    title: "Copy Selected Text",
    subtitle: "Copy the selection from the current application",
    icon: .systemSymbol("selection.pin.in.out"),
    keywords: ["selection", "selected text", "copy"],
    requiredPermissions: [.eventPosting],
    kind: .selection(SelectionCommandMetadata()),
    actions: [
      CommandActionDescriptor(id: SelectionActionID.copy, title: "Copy Selected Text", shortcutHint: "↩")
    ]
  )

  public static func windowCommand(_ operation: WindowOperation) -> CommandDescriptor {
    let presentation = windowPresentation[operation]!
    return CommandDescriptor(
      id: CommandID(rawValue: "builtin.window.\(commandSuffix(operation))"),
      title: presentation.title,
      subtitle: presentation.subtitle,
      icon: .systemSymbol(presentation.icon),
      keywords: ["window", "resize", "move", "layout", presentation.title],
      requiredPermissions: [.eventPosting],
      kind: .window(WindowCommandMetadata(operation: operation.rawValue)),
      actions: [
        CommandActionDescriptor(id: WindowActionID.perform, title: presentation.title, shortcutHint: "↩")
      ]
    )
  }

  public static func layoutCommand(_ layout: WindowLayout) -> CommandDescriptor {
    CommandDescriptor(
      id: CommandID(rawValue: "layout.\(layout.id)"),
      title: layout.name,
      subtitle: layout.isMultiWindow
        ? "Apply \(layout.slots.count)-window arrangement" : "Apply custom window layout",
      icon: .systemSymbol(layout.isMultiWindow ? "rectangle.3.group" : "rectangle.inset.filled"),
      keywords: ["window", "layout", "arrangement", layout.name],
      requiredPermissions: [.eventPosting],
      kind: .windowLayout(WindowLayoutMetadata(layoutID: layout.id)),
      actions: [
        CommandActionDescriptor(id: WindowLayoutActionID.apply, title: "Apply Layout", shortcutHint: "↩"),
        CommandActionDescriptor(id: WindowLayoutActionID.edit, title: "Edit Layout"),
        CommandActionDescriptor(id: WindowLayoutActionID.delete, title: "Delete Layout", role: .destructive),
      ]
    )
  }

  private static func commandSuffix(_ operation: WindowOperation) -> String {
    operation.rawValue.reduce(into: "") { result, character in
      if character.isUppercase {
        result.append("-")
        result.append(character.lowercased())
      } else {
        result.append(character)
      }
    }
  }

  private static let windowPresentation: [WindowOperation: (title: String, subtitle: String, icon: String)] = [
    .leftHalf: ("Window: Left Half", "Move the focused window to the left half", "rectangle.lefthalf.filled"),
    .rightHalf: ("Window: Right Half", "Move the focused window to the right half", "rectangle.righthalf.filled"),
    .topHalf: ("Window: Top Half", "Move the focused window to the top half", "rectangle.tophalf.filled"),
    .bottomHalf: ("Window: Bottom Half", "Move the focused window to the bottom half", "rectangle.bottomhalf.filled"),
    .topLeftQuarter: ("Window: Top Left Quarter", "Move the focused window to the top-left quarter", "rectangle.inset.topleft.filled"),
    .topRightQuarter: ("Window: Top Right Quarter", "Move the focused window to the top-right quarter", "rectangle.inset.topright.filled"),
    .bottomLeftQuarter: ("Window: Bottom Left Quarter", "Move the focused window to the bottom-left quarter", "rectangle.inset.bottomleft.filled"),
    .bottomRightQuarter: ("Window: Bottom Right Quarter", "Move the focused window to the bottom-right quarter", "rectangle.inset.bottomright.filled"),
    .leftThird: ("Window: Left Third", "Move the focused window to the left third", "rectangle.split.3x1.fill"),
    .centerThird: ("Window: Center Third", "Move the focused window to the center third", "rectangle.split.3x1"),
    .rightThird: ("Window: Right Third", "Move the focused window to the right third", "rectangle.split.3x1.fill"),
    .leftTwoThirds: ("Window: Left Two Thirds", "Use the left two-thirds of the display", "rectangle.split.2x1.fill"),
    .rightTwoThirds: ("Window: Right Two Thirds", "Use the right two-thirds of the display", "rectangle.split.2x1.fill"),
    .maximize: ("Window: Maximize", "Fill the display's usable area", "rectangle.fill"),
    .almostMaximize: ("Window: Almost Maximize", "Fill 90% of the display", "rectangle.inset.filled"),
    .center: ("Window: Center", "Center the focused window", "rectangle.center.inset.filled"),
    .smaller: ("Window: Make Smaller", "Reduce the focused window by 5%", "minus.magnifyingglass"),
    .larger: ("Window: Make Larger", "Increase the focused window by 5%", "plus.magnifyingglass"),
    .restore: ("Window: Restore Previous Frame", "Restore the last Hank-managed frame", "arrow.uturn.backward"),
    .nextDisplay: ("Window: Next Display", "Move the focused window to the next display", "display.2"),
    .previousDisplay: ("Window: Previous Display", "Move the focused window to the previous display", "display.2"),
    .nextDesktop: ("Desktop: Next Space", "Switch using the configured Control–Right shortcut", "arrow.right.square"),
    .previousDesktop: ("Desktop: Previous Space", "Switch using the configured Control–Left shortcut", "arrow.left.square"),
  ]
}
