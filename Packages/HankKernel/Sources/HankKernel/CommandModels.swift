import Foundation

public struct CommandID: RawRepresentable, Hashable, Codable, Sendable, ExpressibleByStringLiteral {
  public let rawValue: String

  public init(rawValue: String) {
    self.rawValue = rawValue
  }

  public init(stringLiteral value: String) {
    self.rawValue = value
  }
}

public struct CommandActionID: RawRepresentable, Hashable, Codable, Sendable,
  ExpressibleByStringLiteral
{
  public let rawValue: String

  public init(rawValue: String) {
    self.rawValue = rawValue
  }

  public init(stringLiteral value: String) {
    self.rawValue = value
  }

  public var namespace: String {
    rawValue.split(separator: ".", maxSplits: 1).first.map(String.init) ?? rawValue
  }
}

public struct ProviderID: RawRepresentable, Hashable, Codable, Sendable,
  ExpressibleByStringLiteral
{
  public let rawValue: String

  public init(rawValue: String) { self.rawValue = rawValue }
  public init(stringLiteral value: String) { rawValue = value }
}

public struct CommandScopeID: RawRepresentable, Hashable, Codable, Sendable,
  ExpressibleByStringLiteral
{
  public let rawValue: String

  public init(rawValue: String) { self.rawValue = rawValue }
  public init(stringLiteral value: String) { rawValue = value }

  public static let root: CommandScopeID = "root"
}

public enum CommandMode: Hashable, Codable, Sendable {
  case noView
  case view(CommandScopeID)
  case fallback
}

public enum PermissionKind: String, CaseIterable, Hashable, Codable, Sendable {
  case inputMonitoring
  case eventPosting
  case screenRecording
  case microphone
  case speechRecognition
  case automation
}

public struct RowAccessory: Hashable, Codable, Sendable {
  public enum Style: String, Hashable, Codable, Sendable {
    case text
    case tag
    case timestamp
  }

  public let text: String
  public let style: Style

  public init(text: String, style: Style = .text) {
    self.text = text
    self.style = style
  }
}

public enum IconSource: Hashable, Codable, Sendable {
  case systemSymbol(String)
  case application(URL)
  case file(URL)
  case emoji(String)
  case color(String)
  case none
}

public enum CommandActionRole: String, Codable, Sendable {
  case normal
  case destructive
}

public struct CommandActionDescriptor: Identifiable, Hashable, Codable, Sendable {
  public let id: CommandActionID
  public let title: String
  public let shortcutHint: String?
  public let role: CommandActionRole

  public init(
    id: CommandActionID,
    title: String,
    shortcutHint: String? = nil,
    role: CommandActionRole = .normal
  ) {
    self.id = id
    self.title = title
    self.shortcutHint = shortcutHint
    self.role = role
  }
}

public struct ApplicationMetadata: Hashable, Codable, Sendable {
  public let bundleIdentifier: String?
  public let bundleURL: URL
  public let isRunning: Bool

  public init(bundleIdentifier: String?, bundleURL: URL, isRunning: Bool) {
    self.bundleIdentifier = bundleIdentifier
    self.bundleURL = bundleURL
    self.isRunning = isRunning
  }
}

public enum SystemCommand: String, Hashable, Codable, Sendable {
  case openSettings
  case quitHank
}

public struct FileMetadata: Hashable, Codable, Sendable {
  public let url: URL
  public let contentType: String?

  public init(url: URL, contentType: String? = nil) {
    self.url = url
    self.contentType = contentType
  }
}

public struct ClipboardMetadata: Hashable, Codable, Sendable {
  public let itemID: String
  public let kind: String

  public init(itemID: String, kind: String) {
    self.itemID = itemID
    self.kind = kind
  }
}

public struct CalculatorMetadata: Hashable, Codable, Sendable {
  public let expression: String
  public let result: String

  public init(expression: String, result: String) {
    self.expression = expression
    self.result = result
  }
}

public struct QuicklinkMetadata: Hashable, Codable, Sendable {
  public let quicklinkID: String
  public let query: String

  public init(quicklinkID: String, query: String = "") {
    self.quicklinkID = quicklinkID
    self.query = query
  }
}

public struct EmojiMetadata: Hashable, Codable, Sendable {
  public let value: String
  public let shortcode: String?

  public init(value: String, shortcode: String? = nil) {
    self.value = value
    self.shortcode = shortcode
  }
}

public struct ColorMetadata: Hashable, Codable, Sendable {
  public let hex: String

  public init(hex: String) { self.hex = hex }
}

public struct SnippetMetadata: Hashable, Codable, Sendable {
  public let snippetID: String

  public init(snippetID: String) { self.snippetID = snippetID }
}

public struct UtilityMetadata: Hashable, Codable, Sendable {
  public let identifier: String
  public let argument: String?

  public init(identifier: String, argument: String? = nil) {
    self.identifier = identifier
    self.argument = argument
  }
}

public struct WindowCommandMetadata: Hashable, Codable, Sendable {
  public let operation: String

  public init(operation: String) { self.operation = operation }
}

public struct WindowLayoutMetadata: Hashable, Codable, Sendable {
  public let layoutID: String

  public init(layoutID: String) { self.layoutID = layoutID }
}

public struct MenuItemMetadata: Hashable, Codable, Sendable {
  public let sessionToken: String
  public let targetProcessIdentifier: Int32

  public init(sessionToken: String, targetProcessIdentifier: Int32) {
    self.sessionToken = sessionToken
    self.targetProcessIdentifier = targetProcessIdentifier
  }
}

public struct SelectionCommandMetadata: Hashable, Codable, Sendable {
  public init() {}
}

public struct AICommandMetadata: Hashable, Codable, Sendable {
  public enum Source: String, Hashable, Codable, Sendable {
    case quickAsk
    case chat
    case savedCommand
  }

  public let source: Source
  public let storedCommandID: String?
  public let prompt: String?

  public init(source: Source, storedCommandID: String? = nil, prompt: String? = nil) {
    self.source = source
    self.storedCommandID = storedCommandID
    self.prompt = prompt
  }
}

public enum CommandKind: Hashable, Codable, Sendable {
  case application(ApplicationMetadata)
  case system(SystemCommand)
  case scope(CommandScopeID)
  case file(FileMetadata)
  case clipboard(ClipboardMetadata)
  case calculator(CalculatorMetadata)
  case quicklink(QuicklinkMetadata)
  case emoji(EmojiMetadata)
  case color(ColorMetadata)
  case snippet(SnippetMetadata)
  case utility(UtilityMetadata)
  case window(WindowCommandMetadata)
  case windowLayout(WindowLayoutMetadata)
  case menuItem(MenuItemMetadata)
  case selection(SelectionCommandMetadata)
  case ai(AICommandMetadata)
}

public struct CommandDescriptor: Identifiable, Hashable, Codable, Sendable {
  public let id: CommandID
  public let title: String
  public let subtitle: String?
  public let icon: IconSource
  public let keywords: [String]
  public let aliases: [String]
  public let mode: CommandMode
  public let accessories: [RowAccessory]
  public let requiredPermissions: Set<PermissionKind>
  public let exposesTextualOutput: Bool
  public let kind: CommandKind
  public let actions: [CommandActionDescriptor]

  public init(
    id: CommandID,
    title: String,
    subtitle: String? = nil,
    icon: IconSource = .none,
    keywords: [String] = [],
    aliases: [String] = [],
    mode: CommandMode = .noView,
    accessories: [RowAccessory] = [],
    requiredPermissions: Set<PermissionKind> = [],
    exposesTextualOutput: Bool = false,
    kind: CommandKind,
    actions: [CommandActionDescriptor]
  ) {
    self.id = id
    self.title = title
    self.subtitle = subtitle
    self.icon = icon
    self.keywords = keywords
    self.aliases = aliases
    self.mode = mode
    self.accessories = accessories
    self.requiredPermissions = requiredPermissions
    self.exposesTextualOutput = exposesTextualOutput
    self.kind = kind
    self.actions = actions
  }

  public var primaryAction: CommandActionDescriptor? {
    actions.first
  }

  public func withAliases(_ aliases: [String]) -> CommandDescriptor {
    CommandDescriptor(
      id: id,
      title: title,
      subtitle: subtitle,
      icon: icon,
      keywords: keywords,
      aliases: aliases,
      mode: mode,
      accessories: accessories,
      requiredPermissions: requiredPermissions,
      exposesTextualOutput: exposesTextualOutput,
      kind: kind,
      actions: actions
    )
  }
}

public struct SearchCandidate: Identifiable, Hashable, Sendable {
  public let command: CommandDescriptor
  public let normalizedTitle: String
  public let normalizedKeywords: [String]
  public let normalizedAliases: [String]

  public var id: CommandID { command.id }

  public init(command: CommandDescriptor) {
    self.command = command
    normalizedTitle = SearchNormalization.normalize(command.title)
    normalizedKeywords = command.keywords.map(SearchNormalization.normalize)
    normalizedAliases = command.aliases.map(SearchNormalization.normalize)
  }
}

public struct RankedResult: Identifiable, Hashable, Sendable {
  public let command: CommandDescriptor
  public let score: Double
  public let matchedCharacterOffsets: [Int]
  public let isFavorite: Bool

  public var id: CommandID { command.id }

  public init(
    command: CommandDescriptor,
    score: Double,
    matchedCharacterOffsets: [Int],
    isFavorite: Bool
  ) {
    self.command = command
    self.score = score
    self.matchedCharacterOffsets = matchedCharacterOffsets
    self.isFavorite = isFavorite
  }
}

public enum CommandExecutionResult: Sendable, Equatable {
  case dismiss
  case keepOpen
  case refresh
  case pushScope(CommandScopeID)
  case replaceScope(CommandScopeID)
  case report(CommandExecutionReport)
  case textualOutput(CommandTextualOutput)
}

public struct CommandTextualOutput: Hashable, Codable, Sendable {
  public let title: String
  public let text: String
  public let mediaType: String

  public init(title: String, text: String, mediaType: String = "text/plain") {
    self.title = title
    self.text = text
    self.mediaType = mediaType
  }
}

public enum CommandReportDisposition: String, Hashable, Codable, Sendable {
  case keepOpen
  case dismiss
}

public struct CommandExecutionReport: Hashable, Codable, Sendable {
  public let title: String
  public let details: [String]
  public let disposition: CommandReportDisposition

  public init(
    title: String,
    details: [String] = [],
    disposition: CommandReportDisposition = .keepOpen
  ) {
    self.title = title
    self.details = details
    self.disposition = disposition
  }
}

public struct TargetApplicationContext: Hashable, Codable, Sendable {
  public let processIdentifier: Int32
  public let bundleIdentifier: String?
  public let bundleURL: URL?

  public init(processIdentifier: Int32, bundleIdentifier: String?, bundleURL: URL?) {
    self.processIdentifier = processIdentifier
    self.bundleIdentifier = bundleIdentifier
    self.bundleURL = bundleURL
  }
}

public struct CommandInvocation: Hashable, Codable, Sendable {
  public let command: CommandDescriptor
  public let action: CommandActionDescriptor
  public let scope: CommandScopeID
  public let query: String
  public let targetApplication: TargetApplicationContext?
  public let arguments: [String: String]
  public let mode: CommandInvocationMode

  public init(
    command: CommandDescriptor,
    action: CommandActionDescriptor,
    scope: CommandScopeID = .root,
    query: String = "",
    targetApplication: TargetApplicationContext? = nil,
    arguments: [String: String] = [:],
    mode: CommandInvocationMode = .execute
  ) {
    self.command = command
    self.action = action
    self.scope = scope
    self.query = query
    self.targetApplication = targetApplication
    self.arguments = arguments
    self.mode = mode
  }
}

public enum CommandInvocationMode: String, Hashable, Codable, Sendable {
  case execute
  case captureOnly
}

public struct ProviderSearchRequest: Hashable, Codable, Sendable {
  public let scope: CommandScopeID
  public let query: String
  public let revision: UInt64
  public let limit: Int
  public let targetApplication: TargetApplicationContext?

  public init(
    scope: CommandScopeID,
    query: String,
    revision: UInt64,
    limit: Int = 100,
    targetApplication: TargetApplicationContext? = nil
  ) {
    self.scope = scope
    self.query = query
    self.revision = revision
    self.limit = limit
    self.targetApplication = targetApplication
  }
}

public struct SearchBatch: Hashable, Sendable {
  public let providerID: ProviderID
  public let scope: CommandScopeID
  public let revision: UInt64
  public let results: [RankedResult]
  public let isComplete: Bool

  public init(
    providerID: ProviderID,
    scope: CommandScopeID,
    revision: UInt64,
    results: [RankedResult],
    isComplete: Bool = true
  ) {
    self.providerID = providerID
    self.scope = scope
    self.revision = revision
    self.results = results
    self.isComplete = isComplete
  }
}

public protocol CommandProvider: Sendable {
  var id: ProviderID { get }
  var scopes: Set<CommandScopeID> { get }
  func rootCommands() async -> [CommandDescriptor]
  func search(_ request: ProviderSearchRequest) -> AsyncThrowingStream<SearchBatch, Error>
}

public enum CommandExecutionError: LocalizedError, Sendable, Equatable {
  case missingExecutor(String)
  case unsupportedAction(CommandActionID)
  case applicationUnavailable(URL)
  case actionFailed(String)

  public var errorDescription: String? {
    switch self {
    case .missingExecutor(let namespace):
      "No command executor is registered for “\(namespace)”."
    case .unsupportedAction(let actionID):
      "The action “\(actionID.rawValue)” is not supported."
    case .applicationUnavailable(let url):
      "The application at \(url.path) is no longer available."
    case .actionFailed(let message):
      message
    }
  }
}

public protocol CommandExecutor: Sendable {
  func execute(
    action: CommandActionDescriptor,
    for command: CommandDescriptor
  ) async throws -> CommandExecutionResult
}
