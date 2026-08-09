import AppKit

@MainActor
public enum LauncherKeyCommand {
  case moveUp
  case moveDown
  case executePrimary
  case executeSecondary
  case openActions
  case navigateBack
  case escape
}

@MainActor
final class LauncherSearchField: NSTextField {
  var onKeyCommand: ((LauncherKeyCommand) -> Void)?

  override func keyDown(with event: NSEvent) {
    let commandPressed = event.modifierFlags.intersection(.deviceIndependentFlagsMask).contains(
      .command)
    switch (event.keyCode, commandPressed) {
    case (126, _): onKeyCommand?(.moveUp)
    case (125, _): onKeyCommand?(.moveDown)
    case (36, false), (76, false): onKeyCommand?(.executePrimary)
    case (36, true), (76, true): onKeyCommand?(.executeSecondary)
    case (40, true): onKeyCommand?(.openActions)
    case (51, false) where stringValue.isEmpty: onKeyCommand?(.navigateBack)
    case (53, _): onKeyCommand?(.escape)
    default: super.keyDown(with: event)
    }
  }

  override func performKeyEquivalent(with event: NSEvent) -> Bool {
    let commandPressed = event.modifierFlags.intersection(.deviceIndependentFlagsMask).contains(
      .command)
    if event.keyCode == 40, commandPressed {
      onKeyCommand?(.openActions)
      return true
    }
    return super.performKeyEquivalent(with: event)
  }
}
