import Foundation
import HankAX
import HankBuiltins
import HankKernel
import HankWindowing

actor MenuSearchCache {
  private var values: [MenuCacheKey: [MenuItemSnapshot]] = [:]
  private var activationGeneration: [Int32: UInt64] = [:]

  func generation(for processIdentifier: Int32) -> UInt64 {
    activationGeneration[processIdentifier, default: 0]
  }

  func items(for key: MenuCacheKey) -> [MenuItemSnapshot]? { values[key] }

  func store(_ items: [MenuItemSnapshot], for key: MenuCacheKey) {
    values = values.filter { $0.key.processIdentifier != key.processIdentifier }
    values[key] = items
  }

  func invalidate(processIdentifier: Int32) {
    activationGeneration[processIdentifier, default: 0] &+= 1
    values = values.filter { $0.key.processIdentifier != processIdentifier }
  }

  func invalidateAll() {
    values.removeAll(keepingCapacity: true)
    for key in activationGeneration.keys {
      activationGeneration[key, default: 0] &+= 1
    }
  }
}

struct MenuSearchProvider: CommandProvider {
  let id: ProviderID = "accessibility.menu-search"
  let scopes: Set<CommandScopeID> = [AccessibilityScope.menuSearch]
  let accessibility: AccessibilityService
  let cache: MenuSearchCache
  let showDisabled: Bool
  let populateLazyMenus: Bool

  func rootCommands() async -> [CommandDescriptor] { [Phase3CommandFactory.menuSearchCommand] }

  func search(_ request: ProviderSearchRequest) -> AsyncThrowingStream<SearchBatch, Error> {
    AsyncThrowingStream { continuation in
      let task = Task {
        let signpost = HankSignposts.begin("AXMenuSearch")
        defer { HankSignposts.end("AXMenuSearch", id: signpost) }
        do {
          guard let context = request.targetApplication else {
            throw AXFailure.targetUnavailable
          }
          let target = AXTarget(context)
          let generation = await cache.generation(for: target.processIdentifier)
          let key = MenuCacheKey(
            bundleIdentifier: target.bundleIdentifier ?? "pid.\(target.processIdentifier)",
            version: Self.version(for: target.bundleURL),
            localeIdentifier: Locale.current.identifier,
            processIdentifier: target.processIdentifier,
            activationGeneration: generation
          )
          if let cached = await cache.items(for: key) {
            continuation.yield(
              SearchBatch(
                providerID: id,
                scope: request.scope,
                revision: request.revision,
                results: Self.results(cached, query: request.query, limit: request.limit)
              ))
            continuation.finish()
            return
          }

          var discovered: [MenuItemSnapshot] = []
          var lastYield = ContinuousClock.now
          for try await item in accessibility.menuItems(
            target: target,
            showDisabled: showDisabled,
            populateLazyMenus: populateLazyMenus
          ) {
            try Task.checkCancellation()
            discovered.append(item)
            let now = ContinuousClock.now
            if discovered.count <= 8 || discovered.count.isMultiple(of: 16)
              || lastYield.duration(to: now) >= .milliseconds(35)
            {
              continuation.yield(
                SearchBatch(
                  providerID: id,
                  scope: request.scope,
                  revision: request.revision,
                  results: Self.results(
                    discovered,
                    query: request.query,
                    limit: request.limit
                  ),
                  isComplete: false
                ))
              lastYield = now
            }
          }
          await cache.store(discovered, for: key)
          continuation.yield(
            SearchBatch(
              providerID: id,
              scope: request.scope,
              revision: request.revision,
              results: Self.results(discovered, query: request.query, limit: request.limit)
            ))
          continuation.finish()
        } catch is CancellationError {
          continuation.finish()
        } catch {
          continuation.yield(
            SearchBatch(
              providerID: id,
              scope: request.scope,
              revision: request.revision,
              results: [Self.errorResult(error)]
            ))
          continuation.finish()
        }
      }
      continuation.onTermination = { _ in task.cancel() }
    }
  }

  private static func results(
    _ items: [MenuItemSnapshot],
    query: String,
    limit: Int
  ) -> [RankedResult] {
    let normalized = SearchNormalization.normalize(query)
    return items.enumerated().compactMap { index, item -> RankedResult? in
      let haystack = SearchNormalization.normalize((item.path + [item.title]).joined(separator: " "))
      guard normalized.isEmpty || haystack.contains(normalized) else { return nil }
      let command = CommandDescriptor(
        id: CommandID(rawValue: item.id),
        title: item.title,
        subtitle: item.path.joined(separator: " › "),
        icon: .systemSymbol("menubar.arrow.up.rectangle"),
        accessories: item.shortcut.map { [RowAccessory(text: $0, style: .tag)] } ?? [],
        requiredPermissions: [.eventPosting],
        kind: .menuItem(
          MenuItemMetadata(
            sessionToken: item.sessionToken,
            targetProcessIdentifier: item.targetProcessIdentifier
          )),
        actions: [
          CommandActionDescriptor(
            id: MenuActionID.press,
            title: item.isEnabled ? "Run Menu Command" : "Disabled",
            shortcutHint: "↩"
          )
        ]
      )
      return RankedResult(
        command: command,
        score: Double(100_000 - index),
        matchedCharacterOffsets: [],
        isFavorite: false
      )
    }.prefix(limit).map { $0 }
  }

  private static func version(for bundleURL: URL?) -> String {
    guard let bundleURL, let bundle = Bundle(url: bundleURL) else { return "unknown" }
    let short = bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    let build = bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""
    return "\(short).\(build)"
  }

  private static func errorResult(_ error: Error) -> RankedResult {
    RankedResult(
      command: CommandDescriptor(
        id: "menu.unavailable",
        title: "Application Menus Unavailable",
        subtitle: error.localizedDescription,
        icon: .systemSymbol("exclamationmark.triangle"),
        kind: .utility(UtilityMetadata(identifier: "menu-unavailable")),
        actions: []
      ),
      score: 0,
      matchedCharacterOffsets: [],
      isFavorite: false
    )
  }
}
