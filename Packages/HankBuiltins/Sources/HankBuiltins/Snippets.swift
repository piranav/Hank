import Foundation
import HankKernel
import HankStore

public enum SnippetScope {
  public static let search: CommandScopeID = "snippets"
}

public enum SnippetActionID {
  public static let paste: CommandActionID = "snippet.paste"
  public static let copy: CommandActionID = "snippet.copy"
  public static let edit: CommandActionID = "snippet.edit"
  public static let delete: CommandActionID = "snippet.delete"
}

public enum SnippetTemplateToken: Hashable, Codable, Sendable {
  case text(String)
  case clipboard
  case date(format: String, offset: String?)
  case time(format: String, offset: String?)
  case cursor
  case argument(name: String, defaultValue: String?)
  case uuid
  case shell(command: String)
  case selection
}

public struct SnippetTemplate: Hashable, Codable, Sendable {
  public let tokens: [SnippetTemplateToken]

  public init(tokens: [SnippetTemplateToken]) {
    self.tokens = tokens
  }

  public var requiresShell: Bool {
    tokens.contains { if case .shell = $0 { true } else { false } }
  }

  public var requiresArguments: [String] {
    Array(
      Set(
        tokens.compactMap { token in
          if case .argument(let name, _) = token { name } else { nil }
        })
    ).sorted()
  }

  public var requiresSelection: Bool {
    tokens.contains(.selection)
  }

  public var argumentDefaults: [String: String] {
    tokens.reduce(into: [:]) { result, token in
      guard case .argument(let name, let defaultValue) = token,
        let defaultValue
      else { return }
      result[name] = defaultValue
    }
  }
}

public enum SnippetTemplateError: LocalizedError, Sendable, Equatable {
  case unclosedToken
  case unknownToken(String)
  case missingSelection
  case shellDisabled
  case missingArgument(String)
  case shellFailed(String)

  public var errorDescription: String? {
    switch self {
    case .unclosedToken: "A snippet placeholder is missing its closing brace."
    case .unknownToken(let token): "Unknown snippet placeholder “{\(token)}”."
    case .missingSelection:
      "This snippet needs selected text, but the target application did not provide any."
    case .shellDisabled: "Shell placeholders are disabled in Advanced Settings."
    case .missingArgument(let name): "The snippet requires an argument named “\(name)”."
    case .shellFailed(let message): "The snippet shell command failed: \(message)"
    }
  }
}

public enum SnippetTemplateParser {
  public static func parse(_ source: String) throws -> SnippetTemplate {
    var tokens: [SnippetTemplateToken] = []
    var text = ""
    var index = source.startIndex

    func flushText() {
      guard !text.isEmpty else { return }
      tokens.append(.text(text))
      text.removeAll(keepingCapacity: true)
    }

    while index < source.endIndex {
      if source[index] == "{",
        source.index(after: index) < source.endIndex,
        source[source.index(after: index)] == "{"
      {
        text.append("{")
        index = source.index(index, offsetBy: 2)
        continue
      }
      guard source[index] == "{" else {
        text.append(source[index])
        index = source.index(after: index)
        continue
      }
      flushText()
      guard let close = source[index...].firstIndex(of: "}") else {
        throw SnippetTemplateError.unclosedToken
      }
      let content = String(source[source.index(after: index)..<close])
      tokens.append(try token(from: content))
      index = source.index(after: close)
    }
    flushText()
    return SnippetTemplate(tokens: tokens)
  }

  private static func token(from content: String) throws -> SnippetTemplateToken {
    if content == "clipboard" { return .clipboard }
    if content == "cursor" { return .cursor }
    if content == "uuid" { return .uuid }
    if content == "selection" { return .selection }
    if content == "date" { return .date(format: "yyyy-MM-dd", offset: nil) }
    if content == "time" { return .time(format: "HH:mm", offset: nil) }

    if content.contains("=") {
      return try attributeToken(from: content)
    }

    let parts = content.split(separator: ":", maxSplits: 1).map(String.init)
    guard parts.count == 2 else { throw SnippetTemplateError.unknownToken(content) }
    switch parts[0] {
    case "argument":
      let values = parts[1].split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false)
        .map(String.init)
      guard let name = values.first, !name.isEmpty else {
        throw SnippetTemplateError.unknownToken(content)
      }
      return .argument(
        name: name,
        defaultValue: values.count > 1 ? values[1] : nil
      )
    case "shell":
      guard !parts[1].isEmpty else { throw SnippetTemplateError.unknownToken(content) }
      return .shell(command: parts[1])
    case "date", "time":
      let formatParts = parts[1].split(separator: "|", maxSplits: 1).map(String.init)
      let format =
        formatParts.first?.isEmpty == false
        ? formatParts[0] : (parts[0] == "date" ? "yyyy-MM-dd" : "HH:mm")
      let offset = formatParts.count > 1 ? formatParts[1] : nil
      return parts[0] == "date"
        ? .date(format: format, offset: offset) : .time(format: format, offset: offset)
    default:
      throw SnippetTemplateError.unknownToken(content)
    }
  }

  private static func attributeToken(from content: String) throws -> SnippetTemplateToken {
    let name = content.prefix { !$0.isWhitespace }.lowercased()
    let attributes = Dictionary(
      uniqueKeysWithValues: content.matches(
        of: /([A-Za-z][A-Za-z0-9_-]*)\s*=\s*"([^"]*)"/
      ).map { (String($0.1).lowercased(), String($0.2)) }
    )
    switch name {
    case "argument":
      guard let argumentName = attributes["name"], !argumentName.isEmpty else {
        throw SnippetTemplateError.unknownToken(content)
      }
      return .argument(name: argumentName, defaultValue: attributes["default"])
    case "date":
      return .date(format: attributes["format"] ?? "yyyy-MM-dd", offset: attributes["offset"])
    case "time":
      return .time(format: attributes["format"] ?? "HH:mm", offset: attributes["offset"])
    case "shell":
      guard let command = attributes["command"], !command.isEmpty else {
        throw SnippetTemplateError.unknownToken(content)
      }
      return .shell(command: command)
    default:
      throw SnippetTemplateError.unknownToken(content)
    }
  }
}

public struct SnippetRenderContext: Hashable, Codable, Sendable {
  public let clipboard: String?
  public let selection: String?
  public let arguments: [String: String]
  public let now: Date
  public let shellEnabled: Bool

  public init(
    clipboard: String? = nil,
    selection: String? = nil,
    arguments: [String: String] = [:],
    now: Date = Date(),
    shellEnabled: Bool = false
  ) {
    self.clipboard = clipboard
    self.selection = selection
    self.arguments = arguments
    self.now = now
    self.shellEnabled = shellEnabled
  }
}

public struct RenderedSnippet: Hashable, Codable, Sendable {
  public let text: String
  public let cursorOffsetFromEnd: Int?

  public init(text: String, cursorOffsetFromEnd: Int?) {
    self.text = text
    self.cursorOffsetFromEnd = cursorOffsetFromEnd
  }
}

public actor SnippetRenderer {
  public init() {}

  public func render(
    _ template: SnippetTemplate,
    context: SnippetRenderContext
  ) async throws -> RenderedSnippet {
    var output = ""
    var cursorPosition: Int?
    for token in template.tokens {
      switch token {
      case .text(let value): output += value
      case .clipboard: output += context.clipboard ?? ""
      case .date(let format, let offset):
        output += formatted(context.now, format: format, offset: offset)
      case .time(let format, let offset):
        output += formatted(context.now, format: format, offset: offset)
      case .cursor: cursorPosition = output.count
      case .argument(let name, let defaultValue):
        guard let value = context.arguments[name] ?? defaultValue else {
          throw SnippetTemplateError.missingArgument(name)
        }
        output += value
      case .uuid: output += UUID().uuidString.lowercased()
      case .shell(let command):
        guard context.shellEnabled else { throw SnippetTemplateError.shellDisabled }
        output += try runShell(command)
      case .selection:
        guard let selection = context.selection, !selection.isEmpty else {
          throw SnippetTemplateError.missingSelection
        }
        output += selection
      }
    }
    return RenderedSnippet(
      text: output,
      cursorOffsetFromEnd: cursorPosition.map { output.count - $0 }
    )
  }

  private func formatted(_ date: Date, format: String, offset: String?) -> String {
    let formatter = DateFormatter()
    formatter.locale = .current
    formatter.dateFormat = format
    return formatter.string(from: apply(offset: offset, to: date))
  }

  private func apply(offset: String?, to date: Date) -> Date {
    guard let offset,
      let match = offset.wholeMatch(of: /([+-])(\d+)([dhm])/),
      let value = Int(match.2)
    else { return date }
    let signed = match.1 == "+" ? value : -value
    let component: Calendar.Component = match.3 == "d" ? .day : (match.3 == "h" ? .hour : .minute)
    return Calendar.current.date(byAdding: component, value: signed, to: date) ?? date
  }

  private func runShell(_ command: String) throws -> String {
    let process = Process()
    let output = Pipe()
    let errors = Pipe()
    process.executableURL = URL(filePath: "/bin/zsh")
    process.arguments = ["-lc", command]
    process.standardOutput = output
    process.standardError = errors
    do {
      try process.run()
      process.waitUntilExit()
    } catch {
      throw SnippetTemplateError.shellFailed(error.localizedDescription)
    }
    guard process.terminationStatus == 0 else {
      let data = errors.fileHandleForReading.readDataToEndOfFile()
      throw SnippetTemplateError.shellFailed(String(decoding: data, as: UTF8.self))
    }
    let data = output.fileHandleForReading.readDataToEndOfFile()
    return String(decoding: data, as: UTF8.self).trimmingCharacters(in: .newlines)
  }
}

public struct SnippetProvider: CommandProvider {
  public let id: ProviderID = "snippets"
  public let scopes: Set<CommandScopeID> = [SnippetScope.search]
  private let repository: GRDBUsageRepository

  public init(repository: GRDBUsageRepository) {
    self.repository = repository
  }

  public func rootCommands() async -> [CommandDescriptor] { [Self.rootCommand] }

  public func search(_ request: ProviderSearchRequest) -> AsyncThrowingStream<SearchBatch, Error> {
    AsyncThrowingStream { continuation in
      let task = Task {
        do {
          let snippets = try await repository.snippets(query: request.query).filter(\.isEnabled)
          let results = snippets.prefix(request.limit).map { snippet in
            let requiresSelection =
              (try? SnippetTemplateParser.parse(snippet.body).requiresSelection) ?? false
            return RankedResult(
              command: CommandDescriptor(
                id: CommandID(rawValue: "snippet.\(snippet.id)"),
                title: snippet.name,
                subtitle: "\(snippet.keyword) · \(snippet.body.prefix(100))",
                icon: .systemSymbol("text.badge.plus"),
                requiredPermissions: requiresSelection ? [.eventPosting] : [],
                kind: .snippet(SnippetMetadata(snippetID: snippet.id)),
                actions: [
                  CommandActionDescriptor(
                    id: SnippetActionID.paste, title: "Paste", shortcutHint: "↩"),
                  CommandActionDescriptor(
                    id: SnippetActionID.copy, title: "Copy", shortcutHint: "⌘↩"),
                  CommandActionDescriptor(id: SnippetActionID.edit, title: "Edit Snippet"),
                  CommandActionDescriptor(
                    id: SnippetActionID.delete, title: "Delete Snippet", role: .destructive),
                ]
              ),
              score: snippet.updatedAt.timeIntervalSince1970,
              matchedCharacterOffsets: [],
              isFavorite: false
            )
          }
          continuation.yield(
            SearchBatch(
              providerID: id,
              scope: request.scope,
              revision: request.revision,
              results: Array(results)
            ))
          continuation.finish()
        } catch {
          continuation.finish(throwing: error)
        }
      }
      continuation.onTermination = { _ in task.cancel() }
    }
  }

  public static let rootCommand = CommandDescriptor(
    id: "builtin.snippets",
    title: "Snippets",
    subtitle: "Search and paste reusable text",
    icon: .systemSymbol("text.badge.plus"),
    keywords: ["text expansion", "template", "boilerplate"],
    mode: .view(SnippetScope.search),
    kind: .scope(SnippetScope.search),
    actions: [CommandActionDescriptor(id: ScopeActionID.open, title: "Open", shortcutHint: "↩")]
  )
}
