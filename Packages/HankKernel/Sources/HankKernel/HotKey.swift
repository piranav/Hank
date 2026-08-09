import Foundation

public struct HotKeyModifiers: OptionSet, Hashable, Codable, Sendable {
  public let rawValue: UInt32

  public init(rawValue: UInt32) {
    self.rawValue = rawValue
  }

  public static let command = HotKeyModifiers(rawValue: 1 << 8)
  public static let shift = HotKeyModifiers(rawValue: 1 << 9)
  public static let option = HotKeyModifiers(rawValue: 1 << 11)
  public static let control = HotKeyModifiers(rawValue: 1 << 12)
}

public struct HotKey: Hashable, Codable, Sendable {
  public let keyCode: UInt32
  public let modifiers: HotKeyModifiers

  public init(keyCode: UInt32, modifiers: HotKeyModifiers) {
    self.keyCode = keyCode
    self.modifiers = modifiers
  }

  public static let optionSpace = HotKey(keyCode: 49, modifiers: .option)
}

public enum DoubleTapModifier: String, CaseIterable, Hashable, Codable, Sendable, Identifiable {
  case disabled
  case command
  case option
  case control
  case shift

  public var id: String { rawValue }

  public var title: String {
    switch self {
    case .disabled: "Disabled"
    case .command: "Double-tap Command"
    case .option: "Double-tap Option"
    case .control: "Double-tap Control"
    case .shift: "Double-tap Shift"
    }
  }
}
