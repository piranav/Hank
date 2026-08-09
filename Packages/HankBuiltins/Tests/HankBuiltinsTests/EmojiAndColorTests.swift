import Foundation
import HankKernel
import HankStore
import Testing

@testable import HankBuiltins

@Suite struct EmojiAndColorTests {
  @Test func colorConversionsAndPalettesAreDeterministic() throws {
    let color = try #require(ColorValue(hex: "#FF8000"))
    #expect(color.hex == "#FF8000")
    #expect(color.rgb == "rgb(255, 128, 0)")
    #expect(color.hsl.hasPrefix("hsl(30"))
    #expect(color.oklch.hasPrefix("oklch("))
    #expect(color.palette().count == 8)
    #expect(Set(color.palette().map(\.hex)).count >= 6)
  }

  @Test func generatedEmojiIndexIsSearchableAndIncludesSkinTones() async throws {
    let repository = try GRDBUsageRepository(inMemoryNamed: "EmojiTests-\(UUID().uuidString)")
    let assets = [
      EmojiAsset(value: "👍", name: "thumbs up", keywords: ["approve"]),
      EmojiAsset(value: "👍🏽", name: "thumbs up: medium skin tone", keywords: ["approve"]),
    ]
    let provider = EmojiProvider(repository: repository, assets: assets)
    let request = ProviderSearchRequest(
      scope: EmojiScope.search,
      query: "medium skin",
      revision: 7
    )
    var results: [RankedResult] = []
    for try await batch in provider.search(request) {
      results = batch.results
    }
    #expect(results.count == 1)
    #expect(results.first?.command.title.contains("👍🏽") == true)
  }
}
