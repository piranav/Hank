import AppKit
import Foundation
import HankKernel
import HankStore

public enum CoreUtilityScope {
  public static let files: CommandScopeID = "files"
  public static let calculatorHistory: CommandScopeID = "calculator.history"
  public static let quicklinks: CommandScopeID = "quicklinks"
}

public enum ScopeActionID {
  public static let open: CommandActionID = "scope.open"
}

public enum CalculatorActionID {
  public static let copy: CommandActionID = "calculator.copy"
  public static let paste: CommandActionID = "calculator.paste"
  public static let useAgain: CommandActionID = "calculator.use-again"
}

public enum FileActionID {
  public static let searchQuery: CommandActionID = "file.search-query"
  public static let open: CommandActionID = "file.open"
  public static let openWith: CommandActionID = "file.open-with"
  public static let reveal: CommandActionID = "file.reveal"
  public static let copyPath: CommandActionID = "file.copy-path"
  public static let copyFile: CommandActionID = "file.copy-file"
  public static let quickLook: CommandActionID = "file.quick-look"
  public static let trash: CommandActionID = "file.trash"
  public static let getInfo: CommandActionID = "file.get-info"
  public static let terminal: CommandActionID = "file.open-terminal"
}

public enum QuicklinkActionID {
  public static let open: CommandActionID = "quicklink.open"
  public static let copyURL: CommandActionID = "quicklink.copy-url"
  public static let edit: CommandActionID = "quicklink.edit"
  public static let delete: CommandActionID = "quicklink.delete"
}

public enum Phase2CommandFactory {
  public static func rootCommands() -> [CommandDescriptor] {
    [
      scopedCommand(
        id: "builtin.files.search",
        title: "Search Files",
        subtitle: "Find files with Spotlight",
        icon: "magnifyingglass.circle.fill",
        keywords: ["finder", "spotlight", "documents"],
        scope: CoreUtilityScope.files
      ),
      scopedCommand(
        id: "builtin.calculator.history",
        title: "Calculator History",
        subtitle: "Reuse previous calculations",
        icon: "clock.arrow.circlepath",
        keywords: ["math", "results", "calculations"],
        scope: CoreUtilityScope.calculatorHistory
      ),
      scopedCommand(
        id: "builtin.quicklinks",
        title: "Quicklinks",
        subtitle: "Search the web and open URL templates",
        icon: "link.circle.fill",
        keywords: ["google", "search", "url", "browser"],
        scope: CoreUtilityScope.quicklinks
      ),
    ]
  }

  public static func calculatorResult(_ evaluation: CalculatorEvaluation) -> CommandDescriptor {
    CommandDescriptor(
      id: CommandID(rawValue: "calculator.\(stableHash(evaluation.expression))"),
      title: evaluation.displayValue,
      subtitle: evaluation.rateDate.map { "\(evaluation.expression) · ECB rate \($0)" }
        ?? evaluation.expression,
      icon: .systemSymbol("equal.circle.fill"),
      keywords: ["calculator", "math"],
      accessories: [RowAccessory(text: "Copy")],
      kind: .calculator(
        CalculatorMetadata(expression: evaluation.expression, result: evaluation.displayValue)
      ),
      actions: [
        CommandActionDescriptor(
          id: CalculatorActionID.copy, title: "Copy Result", shortcutHint: "↩"),
        CommandActionDescriptor(
          id: CalculatorActionID.paste, title: "Paste Result", shortcutHint: "⌘↩"),
      ]
    )
  }

  public static func fileSearchFallback(query: String) -> CommandDescriptor {
    CommandDescriptor(
      id: CommandID(rawValue: "file.search.\(stableHash(query))"),
      title: "Search Files for “\(query)”",
      subtitle: "Search your home folder with Spotlight",
      icon: .systemSymbol("doc.text.magnifyingglass"),
      keywords: ["files", "finder", "spotlight"],
      mode: .fallback,
      kind: .utility(UtilityMetadata(identifier: "file-search-query", argument: query)),
      actions: [
        CommandActionDescriptor(
          id: FileActionID.searchQuery,
          title: "Search Files",
          shortcutHint: "↩"
        )
      ]
    )
  }

  private static func scopedCommand(
    id: CommandID,
    title: String,
    subtitle: String,
    icon: String,
    keywords: [String],
    scope: CommandScopeID
  ) -> CommandDescriptor {
    CommandDescriptor(
      id: id,
      title: title,
      subtitle: subtitle,
      icon: .systemSymbol(icon),
      keywords: keywords,
      mode: .view(scope),
      kind: .scope(scope),
      actions: [CommandActionDescriptor(id: ScopeActionID.open, title: "Open", shortcutHint: "↩")]
    )
  }

  private static func stableHash(_ value: String) -> String {
    var hash: UInt64 = 14_695_981_039_346_656_037
    for byte in value.utf8 {
      hash ^= UInt64(byte)
      hash &*= 1_099_511_628_211
    }
    return String(hash, radix: 16)
  }
}

public struct CalculatorHistoryProvider: CommandProvider {
  public let id: ProviderID = "calculator.history"
  public let scopes: Set<CommandScopeID> = [CoreUtilityScope.calculatorHistory]
  private let repository: GRDBUsageRepository

  public init(repository: GRDBUsageRepository) {
    self.repository = repository
  }

  public func rootCommands() async -> [CommandDescriptor] {
    [Phase2CommandFactory.rootCommands()[1]]
  }

  public func search(_ request: ProviderSearchRequest) -> AsyncThrowingStream<SearchBatch, Error> {
    AsyncThrowingStream { continuation in
      let task = Task {
        do {
          let query = SearchNormalization.normalize(request.query)
          let history = try await repository.calculatorHistory(limit: request.limit)
          let results = history.compactMap { entry -> RankedResult? in
            let haystack = SearchNormalization.normalize("\(entry.expression) \(entry.result)")
            guard query.isEmpty || haystack.contains(query) else { return nil }
            let command = CommandDescriptor(
              id: CommandID(rawValue: "calculator.history.\(entry.id)"),
              title: entry.result,
              subtitle: entry.expression,
              icon: .systemSymbol("function"),
              kind: .calculator(
                CalculatorMetadata(expression: entry.expression, result: entry.result)
              ),
              actions: [
                CommandActionDescriptor(
                  id: CalculatorActionID.copy, title: "Copy Result", shortcutHint: "↩"),
                CommandActionDescriptor(
                  id: CalculatorActionID.useAgain, title: "Use in New Calculation",
                  shortcutHint: "⌘↩"),
              ]
            )
            return RankedResult(
              command: command,
              score: entry.createdAt.timeIntervalSince1970,
              matchedCharacterOffsets: [],
              isFavorite: false
            )
          }
          continuation.yield(
            SearchBatch(
              providerID: id,
              scope: request.scope,
              revision: request.revision,
              results: results
            ))
          continuation.finish()
        } catch {
          continuation.finish(throwing: error)
        }
      }
      continuation.onTermination = { _ in task.cancel() }
    }
  }
}

public enum URLTemplateError: LocalizedError, Sendable, Equatable {
  case missingQuery
  case missingArgument(String)
  case invalidURL

  public var errorDescription: String? {
    switch self {
    case .missingQuery: "This quicklink requires a query."
    case .missingArgument(let name): "This quicklink requires “\(name)”."
    case .invalidURL: "The quicklink template did not produce a valid URL."
    }
  }
}

public enum URLTemplateResolver {
  public static func resolve(
    template: String,
    query: String,
    arguments: [String: String] = [:]
  ) throws -> URL {
    var resolved = template
    let placeholders = resolved.matches(of: /\{([A-Za-z][A-Za-z0-9_-]*)\}/).map {
      String($0.1)
    }
    for placeholder in Set(placeholders) {
      let rawValue: String
      if placeholder == "query" {
        guard !query.isEmpty else { throw URLTemplateError.missingQuery }
        rawValue = query
      } else {
        guard let value = arguments[placeholder], !value.isEmpty else {
          throw URLTemplateError.missingArgument(placeholder)
        }
        rawValue = value
      }
      resolved = resolved.replacingOccurrences(
        of: "{\(placeholder)}",
        with: percentEncode(rawValue)
      )
    }
    guard !resolved.contains("{") && !resolved.contains("}"), let url = URL(string: resolved),
      url.scheme != nil
    else { throw URLTemplateError.invalidURL }
    return url
  }

  public static func argumentNames(in template: String) -> [String] {
    Array(
      Set(
        template.matches(of: /\{([A-Za-z][A-Za-z0-9_-]*)\}/)
          .map { String($0.1) }
          .filter { $0 != "query" }
      )
    ).sorted()
  }

  private static func percentEncode(_ value: String) -> String {
    var allowed = CharacterSet.alphanumerics
    allowed.insert(charactersIn: "-._~")
    return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
  }
}

public struct QuicklinkProvider: CommandProvider {
  public let id: ProviderID = "quicklinks"
  public let scopes: Set<CommandScopeID> = [CoreUtilityScope.quicklinks]
  private let repository: GRDBUsageRepository

  public init(repository: GRDBUsageRepository) {
    self.repository = repository
  }

  public func rootCommands() async -> [CommandDescriptor] {
    [Phase2CommandFactory.rootCommands()[2]]
  }

  public func search(_ request: ProviderSearchRequest) -> AsyncThrowingStream<SearchBatch, Error> {
    AsyncThrowingStream { continuation in
      let task = Task {
        do {
          let links = try await repository.quicklinks().filter(\.isEnabled)
          let normalizedQuery = SearchNormalization.normalize(request.query)
          let results = links.prefix(request.limit).map { quicklink in
            let command = CommandDescriptor(
              id: CommandID(rawValue: "quicklink.\(quicklink.id)"),
              title: normalizedQuery.isEmpty ? quicklink.name : "Search \(quicklink.name)",
              subtitle: normalizedQuery.isEmpty ? quicklink.template : request.query,
              icon: .systemSymbol(quicklink.iconName ?? "link"),
              keywords: [quicklink.name, quicklink.template],
              kind: .quicklink(
                QuicklinkMetadata(quicklinkID: quicklink.id, query: request.query)
              ),
              actions: [
                CommandActionDescriptor(
                  id: QuicklinkActionID.open, title: "Open", shortcutHint: "↩"),
                CommandActionDescriptor(
                  id: QuicklinkActionID.copyURL, title: "Copy URL", shortcutHint: "⌘↩"),
                CommandActionDescriptor(id: QuicklinkActionID.edit, title: "Edit Quicklink"),
                CommandActionDescriptor(
                  id: QuicklinkActionID.delete, title: "Delete Quicklink", role: .destructive),
              ]
            )
            return RankedResult(
              command: command,
              score: Double(1_000 - quicklink.sortOrder),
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
}

public struct FileSearchRecord: Hashable, Sendable {
  public let url: URL
  public let displayName: String
  public let contentType: String?
  public let lastUsedAt: Date?

  public init(url: URL, displayName: String, contentType: String?, lastUsedAt: Date?) {
    self.url = url
    self.displayName = displayName
    self.contentType = contentType
    self.lastUsedAt = lastUsedAt
  }
}

public protocol FileSearchBackend: Sendable {
  func search(query: String, wholeDisk: Bool, limit: Int) async throws -> [FileSearchRecord]
}

public actor FileSearchScopeStore {
  private var roots: [URL]
  private var generation: UInt64 = 0

  public init(roots: [URL] = []) {
    self.roots = Self.normalized(roots)
  }

  public func update(roots: [URL]) {
    let normalized = Self.normalized(roots)
    guard normalized != self.roots else { return }
    self.roots = normalized
    generation &+= 1
  }

  fileprivate func snapshot() -> FileSearchScopeSnapshot {
    FileSearchScopeSnapshot(roots: roots, generation: generation)
  }

  private static func normalized(_ roots: [URL]) -> [URL] {
    var seen = Set<String>()
    return roots.compactMap { url in
      let normalized = url.resolvingSymlinksInPath().standardizedFileURL
      guard seen.insert(normalized.path).inserted else { return nil }
      return normalized
    }.sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
  }
}

private struct FileSearchScopeSnapshot: Sendable {
  let roots: [URL]
  let generation: UInt64
}

public final class SpotlightFileSearchBackend: FileSearchBackend, @unchecked Sendable {
  private let scopeStore: FileSearchScopeStore
  private let directIndex = DirectFileSearchIndex()

  public init(scopeStore: FileSearchScopeStore = FileSearchScopeStore()) {
    self.scopeStore = scopeStore
  }

  public func search(query: String, wholeDisk: Bool, limit: Int) async throws
    -> [FileSearchRecord]
  {
    try await Task.sleep(for: .milliseconds(150))
    guard !Task.isCancelled, !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
      return []
    }
    let scope = await scopeStore.snapshot()
    async let spotlightResults = MetadataQuerySession.run(
      query: query,
      wholeDisk: wholeDisk,
      searchRoots: scope.roots,
      limit: limit
    )
    async let directResults = directIndex.search(
      query: query,
      scope: scope,
      limit: limit
    )

    let spotlight = try await spotlightResults
    let direct = await directResults
    return Self.merge(spotlight: spotlight, direct: direct, query: query, limit: limit)
  }

  private static func merge(
    spotlight: [FileSearchRecord],
    direct: [FileSearchRecord],
    query: String,
    limit: Int
  ) -> [FileSearchRecord] {
    var recordsByPath: [String: FileSearchRecord] = [:]
    for record in spotlight + direct {
      recordsByPath[record.url.resolvingSymlinksInPath().standardizedFileURL.path] = record
    }
    let normalizedQuery = FileNameMatcher.normalized(query)
    return recordsByPath.values.sorted { lhs, rhs in
      let lhsName = FileNameMatcher.normalized(lhs.displayName)
      let rhsName = FileNameMatcher.normalized(rhs.displayName)
      let lhsExact = lhsName == normalizedQuery
      let rhsExact = rhsName == normalizedQuery
      if lhsExact != rhsExact { return lhsExact }
      let lhsPrefix = lhsName.hasPrefix(normalizedQuery)
      let rhsPrefix = rhsName.hasPrefix(normalizedQuery)
      if lhsPrefix != rhsPrefix { return lhsPrefix }
      if lhs.lastUsedAt != rhs.lastUsedAt {
        return (lhs.lastUsedAt ?? .distantPast) > (rhs.lastUsedAt ?? .distantPast)
      }
      return lhs.url.path.localizedStandardCompare(rhs.url.path) == .orderedAscending
    }.prefix(limit).map { $0 }
  }
}

private enum FileNameMatcher {
  static func normalized(_ value: String) -> String {
    value.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
      .lowercased()
  }

  static func matches(fileName: String, query: String) -> Bool {
    let name = normalized(fileName)
    let normalizedQuery = normalized(query).trimmingCharacters(in: .whitespacesAndNewlines)
    guard !normalizedQuery.isEmpty else { return false }
    if name.contains(normalizedQuery) { return true }

    let tokens = normalizedQuery.split { character in
      character.isWhitespace || character == "_" || character == "-" || character == "."
    }
    return !tokens.isEmpty && tokens.allSatisfy { name.contains($0) }
  }
}

private actor DirectFileSearchIndex {
  private struct Entry: Sendable {
    let url: URL
    let displayName: String
    let contentType: String?
    let lastUsedAt: Date?
  }

  private var generation: UInt64?
  private var entries: [Entry] = []
  private var buildGeneration: UInt64?
  private var buildTask: Task<[Entry], Never>?

  func search(query: String, scope: FileSearchScopeSnapshot, limit: Int) async
    -> [FileSearchRecord]
  {
    if generation != scope.generation {
      await prepareIndex(for: scope)
    }
    return entries.lazy
      .filter { FileNameMatcher.matches(fileName: $0.displayName, query: query) }
      .prefix(limit * 4)
      .map {
        FileSearchRecord(
          url: $0.url,
          displayName: $0.displayName,
          contentType: $0.contentType,
          lastUsedAt: $0.lastUsedAt
        )
      }
  }

  private func prepareIndex(for scope: FileSearchScopeSnapshot) async {
    if buildGeneration != scope.generation || buildTask == nil {
      buildTask?.cancel()
      buildGeneration = scope.generation
      let roots = scope.roots
      buildTask = Task.detached(priority: .userInitiated) {
        Self.buildIndexSynchronously(roots: roots)
      }
    }

    guard let buildTask else { return }
    let builtEntries = await buildTask.value
    guard buildGeneration == scope.generation else { return }
    entries = builtEntries
    generation = scope.generation
    self.buildTask = nil
  }

  private nonisolated static func buildIndexSynchronously(roots: [URL]) -> [Entry] {
    let resourceKeys: Set<URLResourceKey> = [
      .isDirectoryKey,
      .isRegularFileKey,
      .isPackageKey,
      .nameKey,
      .contentTypeKey,
      .contentAccessDateKey,
      .contentModificationDateKey,
    ]
    var indexedPaths = Set<String>()
    var results: [Entry] = []
    results.reserveCapacity(4_096)

    // Search narrower grants first. This finds an explicitly granted project/folder quickly
    // and prevents a broad ancestor from starving it when the safety cap is reached.
    let orderedRoots = roots.sorted {
      $0.pathComponents.count == $1.pathComponents.count
        ? $0.path.localizedStandardCompare($1.path) == .orderedAscending
        : $0.pathComponents.count > $1.pathComponents.count
    }

    for root in orderedRoots {
      guard !isCurrentTaskCancelled else { return [] }
      guard
        let enumerator = FileManager.default.enumerator(
          at: root,
          includingPropertiesForKeys: Array(resourceKeys),
          options: [.skipsHiddenFiles, .skipsPackageDescendants],
          errorHandler: { _, _ in true }
        )
      else { continue }

      for case let url as URL in enumerator {
        guard !isCurrentTaskCancelled else { return [] }
        if results.count >= 150_000 { break }
        guard let values = try? url.resourceValues(forKeys: resourceKeys) else { continue }
        if values.isDirectory == true { continue }
        guard values.isRegularFile == true else { continue }
        let normalizedURL = url.resolvingSymlinksInPath().standardizedFileURL
        guard indexedPaths.insert(normalizedURL.path).inserted else { continue }
        results.append(
          Entry(
            url: normalizedURL,
            displayName: values.name ?? normalizedURL.lastPathComponent,
            contentType: values.contentType?.identifier,
            lastUsedAt: values.contentAccessDate ?? values.contentModificationDate
          ))
      }
    }
    return results
  }

  private nonisolated static var isCurrentTaskCancelled: Bool {
    withUnsafeCurrentTask { task in
      task?.isCancelled ?? false
    }
  }
}

@MainActor
private final class MetadataQuerySession {
  private let query = NSMetadataQuery()
  private var observer: NSObjectProtocol?
  private var continuation: CheckedContinuation<[FileSearchRecord], Error>?
  private let limit: Int

  private init(limit: Int) {
    self.limit = limit
  }

  static func run(
    query: String,
    wholeDisk: Bool,
    searchRoots: [URL],
    limit: Int
  ) async throws -> [FileSearchRecord] {
    let session = MetadataQuerySession(limit: limit)
    return try await session.start(
      queryText: query,
      wholeDisk: wholeDisk,
      searchRoots: searchRoots
    )
  }

  private func start(queryText: String, wholeDisk: Bool, searchRoots: [URL]) async throws
    -> [FileSearchRecord]
  {
    if !searchRoots.isEmpty {
      let defaultScope: Any =
        wholeDisk ? NSMetadataQueryLocalComputerScope : NSMetadataQueryUserHomeScope
      query.searchScopes = [defaultScope] + searchRoots
    } else {
      query.searchScopes =
        wholeDisk ? [NSMetadataQueryLocalComputerScope] : [NSMetadataQueryUserHomeScope]
    }
    query.predicate = NSPredicate(
      format: "%K CONTAINS[cd] %@",
      NSMetadataItemFSNameKey,
      queryText
    )
    query.sortDescriptors = [NSSortDescriptor(key: NSMetadataItemLastUsedDateKey, ascending: false)]
    observer = NotificationCenter.default.addObserver(
      forName: .NSMetadataQueryDidFinishGathering,
      object: query,
      queue: .main
    ) { [weak self] _ in
      MainActor.assumeIsolated { self?.finish() }
    }
    return try await withTaskCancellationHandler {
      try await withCheckedThrowingContinuation { continuation in
        self.continuation = continuation
        if !query.start() {
          self.continuation = nil
          continuation.resume(returning: [])
        }
      }
    } onCancel: {
      Task { @MainActor in self.cancel() }
    }
  }

  private func finish() {
    query.disableUpdates()
    let records = query.results.prefix(limit).compactMap { value -> FileSearchRecord? in
      guard let item = value as? NSMetadataItem,
        let path = item.value(forAttribute: NSMetadataItemPathKey) as? String
      else { return nil }
      let url = URL(filePath: path)
      let displayName =
        item.value(forAttribute: NSMetadataItemDisplayNameKey) as? String
        ?? url.lastPathComponent
      return FileSearchRecord(
        url: url,
        displayName: displayName,
        contentType: item.value(forAttribute: NSMetadataItemContentTypeKey) as? String,
        lastUsedAt: item.value(forAttribute: NSMetadataItemLastUsedDateKey) as? Date
      )
    }
    cleanup()
    continuation?.resume(returning: records)
    continuation = nil
  }

  private func cancel() {
    cleanup()
    continuation?.resume(throwing: CancellationError())
    continuation = nil
  }

  private func cleanup() {
    query.stop()
    if let observer {
      NotificationCenter.default.removeObserver(observer)
      self.observer = nil
    }
  }
}

public struct FileSearchProvider: CommandProvider {
  public let id: ProviderID = "files"
  public let scopes: Set<CommandScopeID> = [CoreUtilityScope.files]
  private let backend: any FileSearchBackend
  private let wholeDisk: @Sendable () async -> Bool

  public init(
    backend: any FileSearchBackend = SpotlightFileSearchBackend(),
    wholeDisk: @escaping @Sendable () async -> Bool = { false }
  ) {
    self.backend = backend
    self.wholeDisk = wholeDisk
  }

  public func rootCommands() async -> [CommandDescriptor] {
    [Phase2CommandFactory.rootCommands()[0]]
  }

  public func search(_ request: ProviderSearchRequest) -> AsyncThrowingStream<SearchBatch, Error> {
    AsyncThrowingStream { continuation in
      let task = Task {
        do {
          let records = try await backend.search(
            query: request.query,
            wholeDisk: await wholeDisk(),
            limit: request.limit
          )
          try Task.checkCancellation()
          let results = records.map(Self.rankedResult(for:))
          continuation.yield(
            SearchBatch(
              providerID: id,
              scope: request.scope,
              revision: request.revision,
              results: results
            ))
          continuation.finish()
        } catch is CancellationError {
          continuation.finish()
        } catch {
          continuation.finish(throwing: error)
        }
      }
      continuation.onTermination = { _ in task.cancel() }
    }
  }

  public static func rankedResult(for record: FileSearchRecord) -> RankedResult {
    RankedResult(
      command: command(for: record),
      score: record.lastUsedAt?.timeIntervalSince1970 ?? 0,
      matchedCharacterOffsets: [],
      isFavorite: false
    )
  }

  private static func command(for record: FileSearchRecord) -> CommandDescriptor {
    CommandDescriptor(
      id: CommandID(rawValue: "file.\(stablePathHash(record.url))"),
      title: record.displayName,
      subtitle: record.url.deletingLastPathComponent().path,
      icon: .file(record.url),
      kind: .file(FileMetadata(url: record.url, contentType: record.contentType)),
      actions: [
        CommandActionDescriptor(id: FileActionID.open, title: "Open", shortcutHint: "↩"),
        CommandActionDescriptor(
          id: FileActionID.quickLook, title: "Quick Look", shortcutHint: "⌘↩"),
        CommandActionDescriptor(id: FileActionID.openWith, title: "Open With…"),
        CommandActionDescriptor(id: FileActionID.reveal, title: "Show in Finder"),
        CommandActionDescriptor(id: FileActionID.copyPath, title: "Copy Path"),
        CommandActionDescriptor(id: FileActionID.copyFile, title: "Copy File"),
        CommandActionDescriptor(id: FileActionID.getInfo, title: "Get Info"),
        CommandActionDescriptor(id: FileActionID.terminal, title: "Open in Terminal"),
        CommandActionDescriptor(
          id: FileActionID.trash, title: "Move to Trash…", role: .destructive),
      ]
    )
  }

  private static func stablePathHash(_ url: URL) -> String {
    let path = url.resolvingSymlinksInPath().standardizedFileURL.path
    var hash: UInt64 = 14_695_981_039_346_656_037
    for byte in path.utf8 {
      hash ^= UInt64(byte)
      hash &*= 1_099_511_628_211
    }
    return String(hash, radix: 16)
  }
}
