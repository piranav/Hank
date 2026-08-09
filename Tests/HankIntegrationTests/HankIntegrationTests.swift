import Foundation
import HankBuiltins
import HankKernel
import HankStore
import Testing

@Suite struct HankIntegrationTests {
  @Test func persistedFavoriteAppearsInEmptyLauncherResults() async throws {
    let root = FileManager.default.temporaryDirectory
      .appending(path: "HankIntegrationTests-\(UUID().uuidString)", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    let repository = try GRDBUsageRepository(databaseURL: root.appending(path: "Hank.sqlite"))
    let app = ApplicationRecord(
      displayName: "Example App",
      bundleIdentifier: "com.example.App",
      bundleURL: URL(filePath: "/Applications/Example App.app"),
      version: "1"
    )
    try await repository.setFavorite(commandID: app.id, isFavorite: true)
    let usage = try await repository.snapshot()
    let command = ApplicationCommandFactory.command(for: app, isFavorite: true, isRunning: false)
    let results = await RankingService().rank(
      query: "",
      candidates: [SearchCandidate(command: command)],
      usage: usage
    )
    #expect(results.first?.id == app.id)
    #expect(results.first?.isFavorite == true)
  }
}
