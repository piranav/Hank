import AppKit
import HankUI
import SwiftUI

@MainActor
final class SettingsWindowController: NSWindowController, NSWindowDelegate {
  private let model: SettingsViewModel

  init(model: SettingsViewModel) {
    self.model = model
    let hostingController = NSHostingController(rootView: SettingsRootView(model: model))
    let window = NSWindow(contentViewController: hostingController)
    window.title = "Hank Settings"
    window.styleMask = [.titled, .closable, .miniaturizable]
    window.setContentSize(NSSize(width: 856, height: 616))
    window.isReleasedWhenClosed = false
    window.center()
    super.init(window: window)
    window.delegate = self
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) is not supported")
  }

  func show() {
    guard let window else { return }
    NSApp.activate()
    window.center()
    showWindow(nil)
    window.makeKeyAndOrderFront(nil)
  }
}
