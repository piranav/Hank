import Foundation
import HankBuiltins
import HankKernel
import HankStore

@main
enum HankChecks {
  static func main() async throws {
    try checkNormalizationAndFuzzyRanking()
    try await checkDeterministicFrecencyAndFavoriteOrdering()
    try await checkPersistenceAndFavorites()
    try await checkVisibleApplicationSymlink()
    checkStableApplicationCommands()
    print("HankChecks: all deterministic checks passed")
  }

  private static func checkNormalizationAndFuzzyRanking() throws {
    guard SearchNormalization.normalize("  HÁNK   APP ") == "hank app" else {
      throw CheckFailure("Search normalization failed")
    }
    guard
      let consecutive = FuzzyMatcher.match(query: "han", in: "Hank"),
      let gapped = FuzzyMatcher.match(query: "han", in: "Hyper automation network"),
      consecutive.score > gapped.score
    else {
      throw CheckFailure("Fuzzy consecutive-character ranking failed")
    }
  }

  private static func checkDeterministicFrecencyAndFavoriteOrdering() async throws {
    let now = Date(timeIntervalSince1970: 2_000_000_000)
    let alphabetic = candidate(id: "app.a", title: "Same")
    let identifierTieBreak = candidate(id: "app.b", title: "Same")
    let tieResults = await RankingService().rank(
      query: "same",
      candidates: [identifierTieBreak, alphabetic],
      usage: UsageSnapshot(),
      now: now
    )
    guard tieResults.map(\.id) == [alphabetic.id, identifierTieBreak.id] else {
      throw CheckFailure("Deterministic ranking tie-break failed")
    }

    let favorite = candidate(id: "app.favorite", title: "Favorite")
    let recent = candidate(id: "app.recent", title: "Recent")
    let oldFrequent = candidate(id: "app.old", title: "Old Frequent")
    let usage = UsageSnapshot(
      statistics: [
        recent.id: UsageStatistics(useCount: 1, lastUsedAt: now),
        oldFrequent.id: UsageStatistics(
          useCount: 100,
          lastUsedAt: now.addingTimeInterval(-365 * 86_400)
        ),
      ],
      preferences: [favorite.id: CommandPreference(isFavorite: true, favoriteOrder: 0)]
    )
    let emptyResults = await RankingService().rank(
      query: "",
      candidates: [oldFrequent, recent, favorite],
      usage: usage,
      now: now
    )
    guard emptyResults.map(\.id) == [favorite.id, recent.id, oldFrequent.id] else {
      throw CheckFailure("Favorite grouping or frecency decay failed")
    }
  }

  private static func checkPersistenceAndFavorites() async throws {
    let root = FileManager.default.temporaryDirectory
      .appending(path: "HankChecks-\(UUID().uuidString)", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }

    let repository = try GRDBUsageRepository(databaseURL: root.appending(path: "Hank.sqlite"))
    let commandID: CommandID = "app.com.example.Check"
    try await repository.recordUse(commandID: commandID, query: "  Check ", at: Date())
    try await repository.setFavorite(commandID: commandID, isFavorite: true)
    let snapshot = try await repository.snapshot()

    guard snapshot.statistics[commandID]?.useCount == 1 else {
      throw CheckFailure("Usage persistence failed")
    }
    guard snapshot.querySelections["check"]?[commandID] == 1 else {
      throw CheckFailure("Query learning persistence failed")
    }
    guard snapshot.preferences[commandID]?.isFavorite == true else {
      throw CheckFailure("Favorite persistence failed")
    }
  }

  private static func checkStableApplicationCommands() {
    let application = ApplicationRecord(
      displayName: "Check",
      bundleIdentifier: "com.example.Check",
      bundleURL: URL(filePath: "/Applications/Check.app"),
      version: "1"
    )
    precondition(application.id == "app.com.example.Check")
    let command = ApplicationCommandFactory.command(
      for: application, isFavorite: false, isRunning: true)
    precondition(
      command.actions.contains { $0.id == ApplicationActionID.forceQuit && $0.role == .destructive }
    )
  }

  private static func candidate(id: CommandID, title: String) -> SearchCandidate {
    SearchCandidate(
      command: CommandDescriptor(
        id: id,
        title: title,
        kind: .system(.openSettings),
        actions: [CommandActionDescriptor(id: "system.open-settings", title: "Open")]
      )
    )
  }

  private static func checkVisibleApplicationSymlink() async throws {
    let root = FileManager.default.temporaryDirectory
      .appending(path: "HankIndexerChecks-\(UUID().uuidString)", directoryHint: .isDirectory)
    let hiddenApplication = root.appending(
      path: ".Cryptex/Payload/SystemApp.app", directoryHint: .isDirectory)
    let contents = hiddenApplication.appending(path: "Contents", directoryHint: .isDirectory)
    let publicApplication = root.appending(path: "SystemApp.app", directoryHint: .isDirectory)
    let snapshot = root.appending(path: "index.json")

    try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }

    let information: [String: Any] = [
      "CFBundleIdentifier": "com.example.SystemApp",
      "CFBundleName": "System App",
      "CFBundleExecutable": "SystemApp",
      "CFBundlePackageType": "APPL",
    ]
    let plist = try PropertyListSerialization.data(
      fromPropertyList: information,
      format: .xml,
      options: 0
    )
    try plist.write(to: contents.appending(path: "Info.plist"))
    try FileManager.default.createSymbolicLink(
      at: publicApplication,
      withDestinationURL: hiddenApplication
    )

    let indexer = ApplicationIndexer(snapshotURL: snapshot, roots: [root])
    let applications = await indexer.rebuild()
    guard applications.count == 1 else {
      throw CheckFailure("Visible application symlink indexing failed")
    }
    guard applications[0].bundleURL.standardizedFileURL == publicApplication.standardizedFileURL
    else {
      throw CheckFailure("Application index did not preserve the visible public path")
    }
  }
}

private struct CheckFailure: LocalizedError {
  let message: String

  init(_ message: String) {
    self.message = message
  }

  var errorDescription: String? { message }
}
