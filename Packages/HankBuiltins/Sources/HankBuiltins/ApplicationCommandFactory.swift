import Foundation
import HankKernel

public enum ApplicationActionID {
  public static let open: CommandActionID = "application.open"
  public static let openNew: CommandActionID = "application.open-new"
  public static let reveal: CommandActionID = "application.reveal"
  public static let copyPath: CommandActionID = "application.copy-path"
  public static let favorite: CommandActionID = "application.favorite"
  public static let unfavorite: CommandActionID = "application.unfavorite"
  public static let quit: CommandActionID = "application.quit"
  public static let forceQuit: CommandActionID = "application.force-quit"
  public static let uninstall: CommandActionID = "application.uninstall"
}

public enum SystemActionID {
  public static let openSettings: CommandActionID = "system.open-settings"
  public static let quitHank: CommandActionID = "system.quit-hank"
}

public enum ApplicationCommandFactory {
  public static func command(
    for application: ApplicationRecord,
    isFavorite: Bool,
    isRunning: Bool
  ) -> CommandDescriptor {
    var actions = [
      CommandActionDescriptor(
        id: ApplicationActionID.open, title: isRunning ? "Activate" : "Open", shortcutHint: "↩"),
      CommandActionDescriptor(
        id: ApplicationActionID.openNew, title: "Open New Instance", shortcutHint: "⌘↩"),
      CommandActionDescriptor(id: ApplicationActionID.reveal, title: "Show in Finder"),
      CommandActionDescriptor(id: ApplicationActionID.copyPath, title: "Copy Path"),
      CommandActionDescriptor(
        id: isFavorite ? ApplicationActionID.unfavorite : ApplicationActionID.favorite,
        title: isFavorite ? "Remove from Favorites" : "Add to Favorites"
      ),
    ]
    if isRunning {
      actions.append(CommandActionDescriptor(id: ApplicationActionID.quit, title: "Quit"))
      actions.append(
        CommandActionDescriptor(
          id: ApplicationActionID.forceQuit,
          title: "Force Quit…",
          role: .destructive
        )
      )
    }
    actions.append(
      CommandActionDescriptor(
        id: ApplicationActionID.uninstall,
        title: "Uninstall Application…",
        role: .destructive
      ))

    let subtitle = application.bundleURL.deletingLastPathComponent().path
    return CommandDescriptor(
      id: application.id,
      title: application.displayName,
      subtitle: subtitle,
      icon: .application(application.bundleURL),
      keywords: application.keywords + [application.bundleIdentifier].compactMap { $0 },
      kind: .application(
        ApplicationMetadata(
          bundleIdentifier: application.bundleIdentifier,
          bundleURL: application.bundleURL,
          isRunning: isRunning
        )
      ),
      actions: actions
    )
  }

  public static func systemCommands() -> [CommandDescriptor] {
    [
      CommandDescriptor(
        id: "builtin.hank.settings",
        title: "Open Hank Settings",
        subtitle: "General, appearance, and diagnostics",
        icon: .systemSymbol("gearshape.fill"),
        keywords: ["preferences", "configuration", "hotkey"],
        kind: .system(.openSettings),
        actions: [
          CommandActionDescriptor(
            id: SystemActionID.openSettings, title: "Open Settings", shortcutHint: "↩")
        ]
      ),
      CommandDescriptor(
        id: "builtin.hank.quit",
        title: "Quit Hank",
        subtitle: "Stop the launcher",
        icon: .systemSymbol("power"),
        keywords: ["exit", "close"],
        kind: .system(.quitHank),
        actions: [
          CommandActionDescriptor(
            id: SystemActionID.quitHank, title: "Quit Hank", shortcutHint: "↩")
        ]
      ),
    ]
  }
}
