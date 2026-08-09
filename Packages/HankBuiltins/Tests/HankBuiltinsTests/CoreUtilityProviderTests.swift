import Foundation
import HankKernel
import Testing

@testable import HankBuiltins

@Suite struct CoreUtilityProviderTests {
  @Test func urlTemplatesEncodeQueriesAndNamedArguments() throws {
    let url = try URLTemplateResolver.resolve(
      template: "https://example.com/{section}?q={query}",
      query: "swift concurrency & actors",
      arguments: ["section": "Mac apps"]
    )
    #expect(
      url.absoluteString
        == "https://example.com/Mac%20apps?q=swift%20concurrency%20%26%20actors")
    #expect(
      URLTemplateResolver.argumentNames(in: "raycast://x/{one}/{query}/{two}") == ["one", "two"])
  }

  @Test func fileProviderTagsBatchesWithTheRequestRevision() async throws {
    let backend = StubFileBackend()
    let provider = FileSearchProvider(backend: backend)
    let request = ProviderSearchRequest(
      scope: CoreUtilityScope.files,
      query: "notes",
      revision: 42
    )
    var batches: [SearchBatch] = []
    for try await batch in provider.search(request) {
      batches.append(batch)
    }
    #expect(batches.count == 1)
    #expect(batches.first?.revision == 42)
    #expect(batches.first?.results.first?.command.title == "Notes.txt")
  }

  @Test func rootFileFallbackPreservesTheRequestedFilename() {
    let command = Phase2CommandFactory.fileSearchFallback(
      query: "piranav_kandaswamy.pdf"
    )
    #expect(command.mode == .fallback)
    #expect(command.primaryAction?.id == FileActionID.searchQuery)
    guard case .utility(let metadata) = command.kind else {
      Issue.record("Expected file-search utility metadata")
      return
    }
    #expect(metadata.identifier == "file-search-query")
    #expect(metadata.argument == "piranav_kandaswamy.pdf")
  }

  @Test func spotlightBackendFallsBackToDirectSearchWithinGrantedFolders() async throws {
    let temporaryRoot = FileManager.default.temporaryDirectory
      .appending(path: UUID().uuidString, directoryHint: .isDirectory)
    let nested = temporaryRoot.appending(path: "Job Search", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: temporaryRoot) }
    let resume = nested.appending(path: "piranav_kandaswamy.pdf")
    #expect(FileManager.default.createFile(atPath: resume.path, contents: Data("pdf".utf8)))

    let scopes = FileSearchScopeStore(roots: [temporaryRoot])
    let backend = SpotlightFileSearchBackend(scopeStore: scopes)
    let records = try await backend.search(
      query: "piranav kandaswamy.pdf",
      wholeDisk: false,
      limit: 20
    )

    #expect(records.contains { $0.url.standardizedFileURL == resume.standardizedFileURL })
  }

  @Test func publicSystemUtilityCatalogIncludesSafeAndConfirmedOperations() {
    let commands = SystemUtilityCommandFactory.rootCommands()
    let identifiers = Set(
      commands.compactMap { command -> String? in
        if case .utility(let metadata) = command.kind { return metadata.identifier }
        return nil
      })
    #expect(identifiers.contains("sleep"))
    #expect(identifiers.contains("shutdown"))
    #expect(identifiers.contains("wifi-toggle"))
    #expect(identifiers.contains("screenshot"))
    #expect(identifiers.contains("screen-recording"))
    #expect(identifiers.contains("audio-recording"))
    #expect(identifiers.contains("flush-dns-copy"))

    let shutdown = commands.first { $0.id == "builtin.utility.shutdown" }
    #expect(shutdown?.primaryAction?.role == .destructive)
    let flushDNS = commands.first { $0.id == "builtin.utility.flush-dns-copy" }
    #expect(flushDNS?.primaryAction?.role == .normal)
  }
}

private struct StubFileBackend: FileSearchBackend {
  func search(query: String, wholeDisk: Bool, limit: Int) async throws -> [FileSearchRecord] {
    [
      FileSearchRecord(
        url: URL(filePath: "/tmp/Notes.txt"),
        displayName: "Notes.txt",
        contentType: "public.plain-text",
        lastUsedAt: Date(timeIntervalSince1970: 100)
      )
    ]
  }
}
