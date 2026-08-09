import AppKit

@MainActor
public final class PanelPresenter {
  public let panel: CommandPanel
  public var onDismiss: (() -> Void)?

  private var targetApplication: NSRunningApplication?
  private var spaceObserver: NSObjectProtocol?
  private var isHiding = false
  private var isPrewarming = false
  private var activatedApplicationFallback = false
  private var automaticDismissSuspensionCount = 0

  public init(panel: CommandPanel) {
    self.panel = panel
    panel.onResignKey = { [weak self] in
      guard let self, self.panel.isVisible, !self.isHiding, !self.isPrewarming,
        self.automaticDismissSuspensionCount == 0
      else { return }
      self.hide(restoreTarget: false)
    }
    spaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
      forName: NSWorkspace.activeSpaceDidChangeNotification,
      object: nil,
      queue: .main
    ) { [weak self] _ in
      MainActor.assumeIsolated {
        self?.hide(restoreTarget: false)
      }
    }
  }

  public func prewarm() {
    guard !panel.isVisible else { return }
    isPrewarming = true
    let originalFrame = panel.frame
    panel.setFrameOrigin(NSPoint(x: -20_000, y: -20_000))
    panel.orderFront(nil)
    DispatchQueue.main.async { [weak self] in
      guard let self else { return }
      self.panel.orderOut(nil)
      self.panel.setFrame(originalFrame, display: false)
      self.isPrewarming = false
    }
  }

  public func show(
    size: NSSize = NSSize(width: 720, height: 480),
    captureTarget: Bool = true
  ) {
    if captureTarget {
      targetApplication = NSWorkspace.shared.frontmostApplication
    }
    activatedApplicationFallback = false
    positionPanel(size: size)
    panel.makeKeyAndOrderFront(nil)

    DispatchQueue.main.async { [weak self] in
      guard let self, self.panel.isVisible, !self.panel.isKeyWindow else { return }
      self.activatedApplicationFallback = true
      NSApp.activate()
      self.panel.makeKeyAndOrderFront(nil)
    }
  }

  public func hide(restoreTarget: Bool = true) {
    guard panel.isVisible else { return }
    isHiding = true
    panel.orderOut(nil)
    isHiding = false
    if restoreTarget, activatedApplicationFallback {
      restoreTargetApplication()
    }
    activatedApplicationFallback = false
    onDismiss?()
  }

  public func restoreTargetApplication() {
    guard let targetApplication, !targetApplication.isTerminated else { return }
    targetApplication.activate()
  }

  public var capturedTargetApplication: NSRunningApplication? {
    targetApplication
  }

  /// Keeps asynchronous in-panel experiences, such as a streaming AI response,
  /// visible if macOS briefly transfers key status during their setup.
  public func suspendAutomaticDismiss() {
    automaticDismissSuspensionCount += 1
  }

  public func resumeAutomaticDismiss() {
    automaticDismissSuspensionCount = max(0, automaticDismissSuspensionCount - 1)
  }

  public var isAutomaticDismissSuspended: Bool {
    automaticDismissSuspensionCount > 0
  }

  private func positionPanel(size: NSSize) {
    let mouse = NSEvent.mouseLocation
    let screen =
      NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) }
      ?? panel.screen
      ?? NSScreen.main
    guard let visibleFrame = screen?.visibleFrame else { return }

    let inset: CGFloat = 24
    let width = min(size.width, max(420, visibleFrame.width - inset * 2))
    let height = min(size.height, max(280, visibleFrame.height - inset * 2))
    let x = visibleFrame.midX - width / 2
    let desiredTopOffset = min(visibleFrame.height * 0.18, 170)
    let y = visibleFrame.maxY - desiredTopOffset - height
    let clampedY = max(visibleFrame.minY + inset, min(y, visibleFrame.maxY - height - inset))
    panel.setFrame(NSRect(x: x, y: clampedY, width: width, height: height), display: false)
  }
}
