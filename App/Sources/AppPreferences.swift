import Foundation
import HankBuiltins
import HankAI
import HankKernel
import HankUI

@MainActor
final class AppPreferences {
  private enum Key {
    static let hotKeyCode = "hotKey.keyCode"
    static let hotKeyModifiers = "hotKey.modifiers"
    static let menuBarEnabled = "menuBar.enabled"
    static let appearance = "appearance.style"
    static let textScale = "appearance.textScale"
    static let panelSize = "appearance.panelSize"
    static let completedOnboarding = "onboarding.completed"
    static let completedFileSearchAccessOnboarding = "files.accessOnboardingCompleted"
    static let fileSearchWholeDisk = "files.wholeDisk"
    static let clipboardEnabled = "clipboard.enabled"
    static let clipboardRetentionDays = "clipboard.retentionDays"
    static let pasteRestoreDelayMilliseconds = "paste.restoreDelayMilliseconds"
    static let snippetExpansionEnabled = "snippets.expansionEnabled"
    static let snippetShellEnabled = "snippets.shellEnabled"
    static let selectionFallbackEnabled = "accessibility.selectionFallbackEnabled"
    static let showDisabledMenuItems = "accessibility.showDisabledMenuItems"
    static let populateLazyMenus = "accessibility.populateLazyMenus"
    static let defaultAIProviderID = "ai.defaultProviderID"
    static let doubleTapModifier = "hotKey.doubleTapModifier"
    static let performanceHUDEnabled = "debug.performanceHUDEnabled"
  }

  private let defaults: UserDefaults

  var hotKey: HotKey {
    didSet {
      defaults.set(Int(hotKey.keyCode), forKey: Key.hotKeyCode)
      defaults.set(Int(hotKey.modifiers.rawValue), forKey: Key.hotKeyModifiers)
    }
  }

  var menuBarEnabled: Bool {
    didSet { defaults.set(menuBarEnabled, forKey: Key.menuBarEnabled) }
  }

  var appearance: HankAppearance {
    didSet { defaults.set(appearance.rawValue, forKey: Key.appearance) }
  }

  var textScale: Double {
    didSet { defaults.set(textScale, forKey: Key.textScale) }
  }

  var panelSize: HankPanelSize {
    didSet { defaults.set(panelSize.rawValue, forKey: Key.panelSize) }
  }

  var completedOnboarding: Bool {
    didSet { defaults.set(completedOnboarding, forKey: Key.completedOnboarding) }
  }

  var completedFileSearchAccessOnboarding: Bool {
    didSet {
      defaults.set(
        completedFileSearchAccessOnboarding,
        forKey: Key.completedFileSearchAccessOnboarding
      )
    }
  }

  var fileSearchWholeDisk: Bool {
    didSet { defaults.set(fileSearchWholeDisk, forKey: Key.fileSearchWholeDisk) }
  }

  var clipboardEnabled: Bool {
    didSet { defaults.set(clipboardEnabled, forKey: Key.clipboardEnabled) }
  }

  var clipboardRetention: ClipboardRetention {
    didSet { defaults.set(clipboardRetention.rawValue, forKey: Key.clipboardRetentionDays) }
  }

  var pasteRestoreDelayMilliseconds: Int {
    didSet {
      defaults.set(pasteRestoreDelayMilliseconds, forKey: Key.pasteRestoreDelayMilliseconds)
    }
  }

  var snippetExpansionEnabled: Bool {
    didSet { defaults.set(snippetExpansionEnabled, forKey: Key.snippetExpansionEnabled) }
  }

  var snippetShellEnabled: Bool {
    didSet { defaults.set(snippetShellEnabled, forKey: Key.snippetShellEnabled) }
  }

  var selectionFallbackEnabled: Bool {
    didSet { defaults.set(selectionFallbackEnabled, forKey: Key.selectionFallbackEnabled) }
  }

  var showDisabledMenuItems: Bool {
    didSet { defaults.set(showDisabledMenuItems, forKey: Key.showDisabledMenuItems) }
  }

  var populateLazyMenus: Bool {
    didSet { defaults.set(populateLazyMenus, forKey: Key.populateLazyMenus) }
  }

  var defaultAIProviderID: AIProviderID? {
    didSet { defaults.set(defaultAIProviderID?.rawValue ?? "", forKey: Key.defaultAIProviderID) }
  }

  var doubleTapModifier: DoubleTapModifier {
    didSet { defaults.set(doubleTapModifier.rawValue, forKey: Key.doubleTapModifier) }
  }

  var performanceHUDEnabled: Bool {
    didSet { defaults.set(performanceHUDEnabled, forKey: Key.performanceHUDEnabled) }
  }

  init(defaults: UserDefaults = .standard) {
    self.defaults = defaults
    defaults.register(defaults: [
      Key.hotKeyCode: Int(HotKey.optionSpace.keyCode),
      Key.hotKeyModifiers: Int(HotKey.optionSpace.modifiers.rawValue),
      Key.menuBarEnabled: true,
      Key.appearance: HankAppearance.system.rawValue,
      Key.textScale: 1.0,
      Key.panelSize: HankPanelSize.regular.rawValue,
      Key.completedOnboarding: false,
      Key.completedFileSearchAccessOnboarding: false,
      Key.fileSearchWholeDisk: true,
      Key.clipboardEnabled: false,
      Key.clipboardRetentionDays: ClipboardRetention.thirtyDays.rawValue,
      Key.pasteRestoreDelayMilliseconds: 150,
      Key.snippetExpansionEnabled: false,
      Key.snippetShellEnabled: false,
      Key.selectionFallbackEnabled: true,
      Key.showDisabledMenuItems: false,
      Key.populateLazyMenus: false,
      Key.defaultAIProviderID: "",
      Key.doubleTapModifier: DoubleTapModifier.disabled.rawValue,
      Key.performanceHUDEnabled: false,
    ])

    hotKey = HotKey(
      keyCode: UInt32(defaults.integer(forKey: Key.hotKeyCode)),
      modifiers: HotKeyModifiers(rawValue: UInt32(defaults.integer(forKey: Key.hotKeyModifiers)))
    )
    menuBarEnabled = defaults.bool(forKey: Key.menuBarEnabled)
    appearance = HankAppearance(rawValue: defaults.string(forKey: Key.appearance) ?? "") ?? .system
    textScale = min(max(defaults.double(forKey: Key.textScale), 0.9), 1.2)
    panelSize = HankPanelSize(rawValue: defaults.string(forKey: Key.panelSize) ?? "") ?? .regular
    completedOnboarding = defaults.bool(forKey: Key.completedOnboarding)
    completedFileSearchAccessOnboarding = defaults.bool(
      forKey: Key.completedFileSearchAccessOnboarding
    )
    fileSearchWholeDisk = defaults.bool(forKey: Key.fileSearchWholeDisk)
    clipboardEnabled = defaults.bool(forKey: Key.clipboardEnabled)
    clipboardRetention =
      ClipboardRetention(rawValue: defaults.integer(forKey: Key.clipboardRetentionDays))
      ?? .thirtyDays
    pasteRestoreDelayMilliseconds = min(
      max(defaults.integer(forKey: Key.pasteRestoreDelayMilliseconds), 100),
      1_000
    )
    snippetExpansionEnabled = defaults.bool(forKey: Key.snippetExpansionEnabled)
    snippetShellEnabled = defaults.bool(forKey: Key.snippetShellEnabled)
    selectionFallbackEnabled = defaults.bool(forKey: Key.selectionFallbackEnabled)
    showDisabledMenuItems = defaults.bool(forKey: Key.showDisabledMenuItems)
    populateLazyMenus = defaults.bool(forKey: Key.populateLazyMenus)
    let storedAIProviderID = defaults.string(forKey: Key.defaultAIProviderID) ?? ""
    defaultAIProviderID = storedAIProviderID.isEmpty
      ? nil : AIProviderID(rawValue: storedAIProviderID)
    doubleTapModifier =
      DoubleTapModifier(rawValue: defaults.string(forKey: Key.doubleTapModifier) ?? "")
      ?? .disabled
    performanceHUDEnabled = defaults.bool(forKey: Key.performanceHUDEnabled)
    if ProcessInfo.processInfo.arguments.contains("--reset-onboarding") {
      completedOnboarding = false
      completedFileSearchAccessOnboarding = false
    }
  }

  var visualConfiguration: HankVisualConfiguration {
    HankVisualConfiguration(appearance: appearance, textScale: textScale, panelSize: panelSize)
  }
}
