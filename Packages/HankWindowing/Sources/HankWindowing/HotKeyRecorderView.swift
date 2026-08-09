import AppKit
import HankKernel

@MainActor
public final class HotKeyRecorderView: NSControl {
  public var hotKey: HotKey {
    didSet { updateLabel() }
  }
  public var onChange: ((HotKey) -> Void)?
  public var onRejected: ((String) -> Void)?
  public var isUnassigned = false {
    didSet { updateLabel() }
  }

  private let label = NSTextField(labelWithString: "")
  private var isRecording = false

  public init(hotKey: HotKey = .optionSpace) {
    self.hotKey = hotKey
    super.init(frame: NSRect(x: 0, y: 0, width: 150, height: 30))
    wantsLayer = true
    layer?.cornerRadius = 7
    layer?.borderWidth = 1
    label.alignment = .center
    label.font = .monospacedSystemFont(ofSize: 13, weight: .medium)
    label.translatesAutoresizingMaskIntoConstraints = false
    addSubview(label)
    NSLayoutConstraint.activate([
      label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
      label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
      label.centerYAnchor.constraint(equalTo: centerYAnchor),
    ])
    updateLabel()
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) is not supported")
  }

  public override var acceptsFirstResponder: Bool { true }

  public override func mouseDown(with event: NSEvent) {
    window?.makeFirstResponder(self)
    isRecording = true
    updateLabel()
  }

  public override func keyDown(with event: NSEvent) {
    guard isRecording else {
      super.keyDown(with: event)
      return
    }
    if event.keyCode == 53 {
      isRecording = false
      updateLabel()
      return
    }

    let modifiers = Self.carbonModifiers(from: event.modifierFlags)
    let candidate = HotKey(keyCode: UInt32(event.keyCode), modifiers: modifiers)
    guard Self.isAllowed(candidate) else {
      onRejected?("Use at least one modifier and avoid reserved macOS shortcuts.")
      NSSound.beep()
      return
    }

    hotKey = candidate
    isRecording = false
    onChange?(candidate)
    window?.makeFirstResponder(nil)
  }

  public override func resignFirstResponder() -> Bool {
    isRecording = false
    updateLabel()
    return super.resignFirstResponder()
  }

  private func updateLabel() {
    label.stringValue =
      isRecording ? "Press shortcut…" : (isUnassigned ? "Not Set" : Self.displayString(for: hotKey))
    layer?.borderColor = (isRecording ? NSColor.systemOrange : NSColor.separatorColor).cgColor
    layer?.backgroundColor = NSColor.controlBackgroundColor.withAlphaComponent(0.55).cgColor
  }

  public static func carbonModifiers(from flags: NSEvent.ModifierFlags) -> HotKeyModifiers {
    var result: HotKeyModifiers = []
    let flags = flags.intersection(.deviceIndependentFlagsMask)
    if flags.contains(.command) { result.insert(.command) }
    if flags.contains(.shift) { result.insert(.shift) }
    if flags.contains(.option) { result.insert(.option) }
    if flags.contains(.control) { result.insert(.control) }
    return result
  }

  public static func isAllowed(_ hotKey: HotKey) -> Bool {
    guard !hotKey.modifiers.isEmpty else { return false }
    let commandSpace = HotKey(keyCode: 49, modifiers: .command)
    let commandTab = HotKey(keyCode: 48, modifiers: .command)
    let forceQuit = HotKey(keyCode: 53, modifiers: [.command, .option])
    return hotKey != commandSpace && hotKey != commandTab && hotKey != forceQuit
  }

  public static func displayString(for hotKey: HotKey) -> String {
    var value = ""
    if hotKey.modifiers.contains(.control) { value += "⌃" }
    if hotKey.modifiers.contains(.option) { value += "⌥" }
    if hotKey.modifiers.contains(.shift) { value += "⇧" }
    if hotKey.modifiers.contains(.command) { value += "⌘" }
    value += keyName(keyCode: hotKey.keyCode)
    return value
  }

  private static func keyName(keyCode: UInt32) -> String {
    switch keyCode {
    case 49: "Space"
    case 36: "Return"
    case 48: "Tab"
    case 53: "Escape"
    case 123: "←"
    case 124: "→"
    case 125: "↓"
    case 126: "↑"
    default: "Key \(keyCode)"
    }
  }
}
