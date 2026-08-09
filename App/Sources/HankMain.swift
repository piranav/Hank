import AppKit
import HankStore
import OSLog

@main
enum HankMain {
  @MainActor
  static func main() {
    let application = NSApplication.shared
    let delegate = AppDelegate()
    application.delegate = delegate
    application.run()
    withExtendedLifetime(delegate) {}
  }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
  private let logger = Logger(subsystem: "com.piranav.Hank", category: "Lifecycle")
  private var coordinator: AppCoordinator?

  func applicationDidFinishLaunching(_ notification: Notification) {
    do {
      let paths = try HankPaths.live()
      let repository = try GRDBUsageRepository(databaseURL: paths.databaseURL)
      let coordinator = AppCoordinator(paths: paths, usageRepository: repository)
      self.coordinator = coordinator
      coordinator.start()
    } catch {
      logger.critical("Hank failed to start: \(error.localizedDescription, privacy: .public)")
      let alert = NSAlert(error: error)
      alert.messageText = "Hank could not start"
      NSApp.activate()
      alert.runModal()
      NSApp.terminate(nil)
    }
  }

  func applicationWillTerminate(_ notification: Notification) {
    coordinator?.stop()
  }

  func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    false
  }
}
