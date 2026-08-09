import AppKit
import HankKernel
import Testing

@testable import HankUI

@MainActor
@Suite struct HankThemeTests {
  @Test func menuBarArtworkUsesTemplateRendering() {
    let image = HankArtwork.monogramImage(size: 18, template: true)

    #expect(image.isTemplate)
    #expect(image.size == NSSize(width: 18, height: 18))
    #expect(image.tiffRepresentation != nil)
  }

  @Test func panelSizesAreOrderedAndUsable() {
    #expect(HankPanelSize.compact.size.width < HankPanelSize.regular.size.width)
    #expect(HankPanelSize.regular.size.width < HankPanelSize.large.size.width)
    #expect(HankPanelSize.compact.size.height >= 400)
  }

  @Test func escapeReturnsFromActionsThenDismissesLauncher() {
    let launcher = LauncherViewController()
    let delegate = LauncherDelegateSpy()
    launcher.delegate = delegate
    launcher.loadView()

    let command = CommandDescriptor(
      id: "app.example",
      title: "Example",
      kind: .system(.openSettings),
      actions: [CommandActionDescriptor(id: "system.open-settings", title: "Open")]
    )
    launcher.setResults([
      RankedResult(
        command: command,
        score: 1,
        matchedCharacterOffsets: [],
        isFavorite: false
      )
    ])
    launcher.openActionsForTesting()

    let control = NSControl(frame: .zero)
    let textView = NSTextView(frame: .zero)
    let selector = #selector(NSResponder.cancelOperation(_:))
    #expect(launcher.control(control, textView: textView, doCommandBy: selector))
    #expect(!delegate.didRequestDismiss)
    #expect(launcher.control(control, textView: textView, doCommandBy: selector))
    #expect(delegate.didRequestDismiss)
  }

  @Test func scopedNavigationRestoresQueryAndDoesNotTreatEscapeAsBack() {
    let launcher = LauncherViewController()
    let delegate = LauncherDelegateSpy()
    launcher.delegate = delegate
    launcher.loadView()
    launcher.setQuery("original", notifyDelegate: false)
    launcher.pushScope("files", title: "Search Files", placeholder: "Search files…")
    launcher.setQuery("report", notifyDelegate: false)

    #expect(launcher.currentScope == "files")
    #expect(launcher.popScope())
    #expect(launcher.currentScope == .root)
    #expect(launcher.query == "original")

    launcher.pushScope("files", title: "Search Files")
    let control = NSControl(frame: .zero)
    let textView = NSTextView(frame: .zero)
    #expect(
      launcher.control(
        control,
        textView: textView,
        doCommandBy: #selector(NSResponder.cancelOperation(_:))
      ))
    #expect(delegate.didRequestDismiss)
  }

  @Test func scopedNavigationAcceptsAnInitialQuery() {
    let launcher = LauncherViewController()
    let delegate = LauncherDelegateSpy()
    launcher.delegate = delegate
    launcher.loadView()
    launcher.setQuery("resume", notifyDelegate: false)
    launcher.pushScope(
      "files",
      title: "Search Files",
      placeholder: "Search files…",
      initialQuery: "piranav_kandaswamy.pdf"
    )

    #expect(launcher.currentScope == "files")
    #expect(launcher.query == "piranav_kandaswamy.pdf")
    #expect(delegate.lastQuery == "piranav_kandaswamy.pdf")
    #expect(launcher.popScope())
    #expect(launcher.query == "resume")
  }
}

@MainActor
private final class LauncherDelegateSpy: LauncherViewControllerDelegate {
  var didRequestDismiss = false
  var lastQuery: String?

  func launcher(_ launcher: LauncherViewController, queryDidChange query: String) {
    lastQuery = query
  }

  func launcher(
    _ launcher: LauncherViewController,
    execute action: CommandActionDescriptor,
    for command: CommandDescriptor
  ) {}

  func launcherDidRequestDismiss(_ launcher: LauncherViewController) {
    didRequestDismiss = true
  }
}
