import AppKit

@MainActor
public final class CommandPanel: NSPanel {
  public var onResignKey: (() -> Void)?

  public override var canBecomeKey: Bool { true }
  public override var canBecomeMain: Bool { false }

  public init(contentRect: NSRect = NSRect(x: 0, y: 0, width: 720, height: 480)) {
    super.init(
      contentRect: contentRect,
      styleMask: [.nonactivatingPanel],
      backing: .buffered,
      defer: false
    )
    configure()
  }

  public override func resignKey() {
    super.resignKey()
    onResignKey?()
  }

  private func configure() {
    isMovableByWindowBackground = false
    hidesOnDeactivate = false
    isReleasedWhenClosed = false
    animationBehavior = .none
    level = .floating
    collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
    sharingType = .none
    hasShadow = true
    isOpaque = false
    backgroundColor = .clear
  }
}
