import AppKit
import HankAX
import HankUI
import SwiftUI

@MainActor
final class WindowLayoutEditorWindowController: NSWindowController, NSWindowDelegate {
  private var saveHandler: ((WindowLayout) -> Void)?

  init() {
    super.init(window: nil)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) is not supported")
  }

  func edit(
    _ layout: WindowLayout,
    displayIdentifiers: [String],
    onSave: @escaping (WindowLayout) -> Void
  ) {
    saveHandler = onSave
    let view = WindowLayoutEditorView(
      layout: layout,
      displayIdentifiers: displayIdentifiers,
      onSave: { [weak self] layout in
        self?.saveHandler?(layout)
        self?.close()
      },
      onCancel: { [weak self] in self?.close() }
    )
    let hostingController = NSHostingController(rootView: view)
    let editorWindow: NSWindow
    if let window {
      editorWindow = window
      editorWindow.contentViewController = hostingController
    } else {
      editorWindow = NSWindow(contentViewController: hostingController)
      editorWindow.title = "Hank Window Layout Editor"
      editorWindow.styleMask = [.titled, .closable, .miniaturizable, .resizable]
      editorWindow.minSize = NSSize(width: 760, height: 520)
      editorWindow.setContentSize(NSSize(width: 900, height: 640))
      editorWindow.isReleasedWhenClosed = false
      editorWindow.delegate = self
      window = editorWindow
    }
    NSApp.activate()
    editorWindow.center()
    showWindow(nil)
    editorWindow.makeKeyAndOrderFront(nil)
  }

  func windowWillClose(_ notification: Notification) {
    saveHandler = nil
  }
}
