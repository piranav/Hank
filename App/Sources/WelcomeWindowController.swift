import AppKit
import HankUI
import SwiftUI

@MainActor
final class WelcomeWindowController: NSWindowController {
  init(onContinue: @escaping () -> Void, onOpenSettings: @escaping () -> Void) {
    let root = WelcomeView(onContinue: onContinue, onOpenSettings: onOpenSettings)
    let hostingController = NSHostingController(rootView: root)
    let window = NSWindow(contentViewController: hostingController)
    window.title = "Welcome to Hank"
    window.styleMask = [.titled, .closable, .fullSizeContentView]
    window.titlebarAppearsTransparent = true
    window.titleVisibility = .hidden
    window.isMovableByWindowBackground = true
    window.isReleasedWhenClosed = false
    window.setContentSize(NSSize(width: 520, height: 430))
    window.center()
    super.init(window: window)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) is not supported")
  }

  func show() {
    NSApp.activate()
    window?.center()
    showWindow(nil)
    window?.makeKeyAndOrderFront(nil)
  }
}
