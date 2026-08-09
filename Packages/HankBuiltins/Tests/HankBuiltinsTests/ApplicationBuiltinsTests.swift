import Foundation
import HankKernel
import Testing

@testable import HankBuiltins

@Suite struct ApplicationBuiltinsTests {
  @Test func bundleIdentifierCreatesStableCommandID() {
    let record = ApplicationRecord(
      displayName: "Example",
      bundleIdentifier: "com.example.App",
      bundleURL: URL(filePath: "/Applications/Example.app"),
      version: "1"
    )
    #expect(record.id == "app.com.example.App")
  }

  @Test func pathFallbackHashIsDeterministic() {
    #expect(
      StablePathHash.hex("/Applications/Test.app") == StablePathHash.hex("/Applications/Test.app"))
    #expect(StablePathHash.hex("/Applications/A.app") != StablePathHash.hex("/Applications/B.app"))
  }

  @Test func runningApplicationIncludesProcessActionsAndConfirmationAction() {
    let record = ApplicationRecord(
      displayName: "Example",
      bundleIdentifier: "com.example.App",
      bundleURL: URL(filePath: "/Applications/Example.app"),
      version: "1"
    )
    let command = ApplicationCommandFactory.command(for: record, isFavorite: false, isRunning: true)
    #expect(command.actions.contains { $0.id == ApplicationActionID.quit })
    #expect(command.actions.first { $0.id == ApplicationActionID.forceQuit }?.role == .destructive)
  }

  @Test func indexerDeduplicatesEquivalentBundles() async throws {
    let root = FileManager.default.temporaryDirectory
      .appending(path: "HankIndexerTests-\(UUID().uuidString)", directoryHint: .isDirectory)
    let first = root.appending(path: "First.app/Contents", directoryHint: .isDirectory)
    let second = root.appending(path: "Second.app/Contents", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(
      at: first.appending(path: "MacOS"), withIntermediateDirectories: true)
    try FileManager.default.createDirectory(
      at: second.appending(path: "MacOS"), withIntermediateDirectories: true)
    try writeInfoPlist(to: first, displayName: "First", bundleIdentifier: "com.example.same")
    try writeInfoPlist(to: second, displayName: "Second", bundleIdentifier: "com.example.same")

    let indexer = ApplicationIndexer(
      snapshotURL: root.appending(path: "snapshot.json"), roots: [root])
    let applications = await indexer.rebuild()
    #expect(applications.count == 1)
    #expect(await indexer.cachedApplications().count == 1)
  }

  private func writeInfoPlist(to contentsURL: URL, displayName: String, bundleIdentifier: String)
    throws
  {
    let plist: [String: Any] = [
      "CFBundleDisplayName": displayName,
      "CFBundleName": displayName,
      "CFBundleIdentifier": bundleIdentifier,
      "CFBundleExecutable": "Example",
      "CFBundlePackageType": "APPL",
    ]
    let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
    try data.write(to: contentsURL.appending(path: "Info.plist"))
  }
}
