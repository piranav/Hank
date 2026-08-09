import CoreGraphics
import Foundation
import HankKernel

public struct AXTarget: Hashable, Codable, Sendable {
  public let processIdentifier: Int32
  public let bundleIdentifier: String?
  public let bundleURL: URL?

  public init(processIdentifier: Int32, bundleIdentifier: String?, bundleURL: URL?) {
    self.processIdentifier = processIdentifier
    self.bundleIdentifier = bundleIdentifier
    self.bundleURL = bundleURL
  }

  public init(_ context: TargetApplicationContext) {
    self.init(
      processIdentifier: context.processIdentifier,
      bundleIdentifier: context.bundleIdentifier,
      bundleURL: context.bundleURL
    )
  }
}

public enum AXCapability: String, CaseIterable, Hashable, Codable, Sendable {
  case selectedText
  case windowPosition
  case windowSize
  case menuBar
  case eventPosting
}

public enum AXFailure: LocalizedError, Hashable, Codable, Sendable {
  case permissionRequired
  case targetUnavailable
  case noFocusedElement
  case noSelection
  case noFocusedWindow
  case secureInput
  case unsupported(String)
  case cannotComplete(String)
  case staleElement
  case timedOut

  public var errorDescription: String? {
    switch self {
    case .permissionRequired:
      "Hank needs Accessibility access for this command."
    case .targetUnavailable:
      "The application that was active before Hank is no longer available."
    case .noFocusedElement:
      "The target application does not expose its focused control."
    case .noSelection:
      "No selected text is available in the target application."
    case .noFocusedWindow:
      "The target application does not have a manageable window."
    case .secureInput:
      "Hank never reads text while macOS Secure Input is active."
    case .unsupported(let operation):
      "The target application does not support \(operation)."
    case .cannotComplete(let operation):
      "macOS could not complete \(operation)."
    case .staleElement:
      "The target window or menu changed before Hank could use it."
    case .timedOut:
      "The target application did not respond to Accessibility in time."
    }
  }
}

public struct WindowFrame: Hashable, Codable, Sendable {
  public var x: Double
  public var y: Double
  public var width: Double
  public var height: Double

  public init(x: Double, y: Double, width: Double, height: Double) {
    self.x = x
    self.y = y
    self.width = width
    self.height = height
  }

  public init(_ rect: CGRect) {
    self.init(x: rect.minX, y: rect.minY, width: rect.width, height: rect.height)
  }

  public var cgRect: CGRect { CGRect(x: x, y: y, width: width, height: height) }
}

public struct NormalizedWindowFrame: Hashable, Codable, Sendable {
  public var x: Double
  public var y: Double
  public var width: Double
  public var height: Double

  public init(x: Double, y: Double, width: Double, height: Double) {
    self.x = x
    self.y = y
    self.width = width
    self.height = height
  }

  public var isValid: Bool {
    x.isFinite && y.isFinite && width.isFinite && height.isFinite
      && x >= 0 && y >= 0 && width >= 0.05 && height >= 0.05
      && x + width <= 1.000_001 && y + height <= 1.000_001
  }

  public func resolved(in visibleFrame: WindowFrame) -> WindowFrame {
    WindowFrame(
      x: visibleFrame.x + x * visibleFrame.width,
      y: visibleFrame.y + y * visibleFrame.height,
      width: width * visibleFrame.width,
      height: height * visibleFrame.height
    )
  }

  public static func normalize(_ frame: WindowFrame, in visibleFrame: WindowFrame)
    -> NormalizedWindowFrame
  {
    guard visibleFrame.width > 0, visibleFrame.height > 0 else {
      return NormalizedWindowFrame(x: 0, y: 0, width: 1, height: 1)
    }
    return NormalizedWindowFrame(
      x: (frame.x - visibleFrame.x) / visibleFrame.width,
      y: (frame.y - visibleFrame.y) / visibleFrame.height,
      width: frame.width / visibleFrame.width,
      height: frame.height / visibleFrame.height
    )
  }
}

public struct ScreenSnapshot: Identifiable, Hashable, Codable, Sendable {
  public let id: UInt32
  public let persistentIdentifier: String
  public let frame: WindowFrame
  public let visibleFrame: WindowFrame
  public let isPrimary: Bool

  public init(
    id: UInt32,
    persistentIdentifier: String,
    frame: WindowFrame,
    visibleFrame: WindowFrame,
    isPrimary: Bool
  ) {
    self.id = id
    self.persistentIdentifier = persistentIdentifier
    self.frame = frame
    self.visibleFrame = visibleFrame
    self.isPrimary = isPrimary
  }
}

public struct WindowIdentity: Hashable, Codable, Sendable {
  public let processIdentifier: Int32
  public let value: String

  public init(processIdentifier: Int32, value: String) {
    self.processIdentifier = processIdentifier
    self.value = value
  }
}

public struct WindowSnapshot: Identifiable, Hashable, Codable, Sendable {
  public let id: WindowIdentity
  public let sessionToken: String
  public let target: AXTarget
  public let title: String
  public let frame: WindowFrame
  public let screenIdentifier: String?
  public let isFocused: Bool
  public let isMain: Bool

  public init(
    id: WindowIdentity,
    sessionToken: String,
    target: AXTarget,
    title: String,
    frame: WindowFrame,
    screenIdentifier: String?,
    isFocused: Bool,
    isMain: Bool
  ) {
    self.id = id
    self.sessionToken = sessionToken
    self.target = target
    self.title = title
    self.frame = frame
    self.screenIdentifier = screenIdentifier
    self.isFocused = isFocused
    self.isMain = isMain
  }
}

public enum ScreenTarget: Hashable, Codable, Sendable {
  case targetDisplay
  case persistentIdentifier(String)
}

public struct WindowPlacement: Hashable, Codable, Sendable {
  public let windowToken: String
  public let normalizedFrame: NormalizedWindowFrame
  public let screen: ScreenTarget

  public init(
    windowToken: String,
    normalizedFrame: NormalizedWindowFrame,
    screen: ScreenTarget = .targetDisplay
  ) {
    self.windowToken = windowToken
    self.normalizedFrame = normalizedFrame
    self.screen = screen
  }
}

public enum WindowOperation: String, CaseIterable, Hashable, Codable, Sendable {
  case leftHalf
  case rightHalf
  case topHalf
  case bottomHalf
  case topLeftQuarter
  case topRightQuarter
  case bottomLeftQuarter
  case bottomRightQuarter
  case leftThird
  case centerThird
  case rightThird
  case leftTwoThirds
  case rightTwoThirds
  case maximize
  case almostMaximize
  case center
  case smaller
  case larger
  case restore
  case nextDisplay
  case previousDisplay
  case nextDesktop
  case previousDesktop
}

public struct WindowLayoutSlot: Identifiable, Hashable, Codable, Sendable {
  public var id: String
  public var bundleIdentifier: String?
  public var titlePattern: String?
  public var frame: NormalizedWindowFrame
  public var displayIdentifier: String?
  public var sortOrder: Int

  public init(
    id: String = UUID().uuidString,
    bundleIdentifier: String? = nil,
    titlePattern: String? = nil,
    frame: NormalizedWindowFrame,
    displayIdentifier: String? = nil,
    sortOrder: Int = 0
  ) {
    self.id = id
    self.bundleIdentifier = bundleIdentifier
    self.titlePattern = titlePattern
    self.frame = frame
    self.displayIdentifier = displayIdentifier
    self.sortOrder = sortOrder
  }
}

public struct WindowLayout: Identifiable, Hashable, Codable, Sendable {
  public var id: String
  public var name: String
  public var isMultiWindow: Bool
  public var slots: [WindowLayoutSlot]
  public var createdAt: Date
  public var updatedAt: Date

  public init(
    id: String = UUID().uuidString,
    name: String,
    isMultiWindow: Bool = false,
    slots: [WindowLayoutSlot],
    createdAt: Date = Date(),
    updatedAt: Date = Date()
  ) {
    self.id = id
    self.name = name
    self.isMultiWindow = isMultiWindow
    self.slots = slots
    self.createdAt = createdAt
    self.updatedAt = updatedAt
  }
}

public struct WindowArrangementReport: Hashable, Codable, Sendable {
  public let movedWindowCount: Int
  public let skippedReasons: [String]

  public init(movedWindowCount: Int, skippedReasons: [String]) {
    self.movedWindowCount = movedWindowCount
    self.skippedReasons = skippedReasons
  }
}

public struct MenuCacheKey: Hashable, Codable, Sendable {
  public let bundleIdentifier: String
  public let version: String
  public let localeIdentifier: String
  public let processIdentifier: Int32
  public let activationGeneration: UInt64

  public init(
    bundleIdentifier: String,
    version: String,
    localeIdentifier: String,
    processIdentifier: Int32,
    activationGeneration: UInt64
  ) {
    self.bundleIdentifier = bundleIdentifier
    self.version = version
    self.localeIdentifier = localeIdentifier
    self.processIdentifier = processIdentifier
    self.activationGeneration = activationGeneration
  }
}

public struct MenuItemSnapshot: Identifiable, Hashable, Codable, Sendable {
  public let id: String
  public let sessionToken: String
  public let targetProcessIdentifier: Int32
  public let title: String
  public let path: [String]
  public let shortcut: String?
  public let isEnabled: Bool

  public init(
    id: String,
    sessionToken: String,
    targetProcessIdentifier: Int32,
    title: String,
    path: [String],
    shortcut: String?,
    isEnabled: Bool
  ) {
    self.id = id
    self.sessionToken = sessionToken
    self.targetProcessIdentifier = targetProcessIdentifier
    self.title = title
    self.path = path
    self.shortcut = shortcut
    self.isEnabled = isEnabled
  }
}

public struct SelectionCapture: Hashable, Codable, Sendable {
  public enum Method: String, Hashable, Codable, Sendable {
    case accessibility
    case pasteboardFallback
  }

  public let text: String
  public let method: Method
  public let target: AXTarget

  public init(text: String, method: Method, target: AXTarget) {
    self.text = text
    self.method = method
    self.target = target
  }
}
