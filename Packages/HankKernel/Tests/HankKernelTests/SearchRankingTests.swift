import Foundation
import Testing

@testable import HankKernel

@Suite struct SearchRankingTests {
  @Test func consecutiveMatchOutranksGappedMatch() {
    let consecutive = FuzzyMatcher.match(query: "han", in: "Hank")
    let gapped = FuzzyMatcher.match(query: "han", in: "Hyper automation network")
    #expect(consecutive != nil)
    #expect(gapped != nil)
    #expect((consecutive?.score ?? 0) > (gapped?.score ?? 0))
  }

  @Test func normalizationFoldsCaseWidthAndDiacritics() {
    #expect(SearchNormalization.normalize("  HÁNK   APP  ") == "hank app")
  }

  @Test func nonSubsequenceDoesNotMatch() {
    #expect(FuzzyMatcher.match(query: "xyz", in: "Hank") == nil)
  }

  @Test func exactQueryLearningPinsHistoricalSelection() async {
    let chrome = candidate(id: "app.chrome", title: "Google Chrome")
    let calendar = candidate(id: "app.calendar", title: "Google Calendar")
    let usage = UsageSnapshot(querySelections: ["gc": [calendar.id: 2]])
    let results = await RankingService().rank(
      query: "gc",
      candidates: [chrome, calendar],
      usage: usage
    )
    #expect(results.first?.id == calendar.id)
  }

  @Test func emptyQueryContainsOnlyFavoritesAndUsedCommands() async {
    let favorite = candidate(id: "app.favorite", title: "Favorite")
    let recent = candidate(id: "app.recent", title: "Recent")
    let unused = candidate(id: "app.unused", title: "Unused")
    let usage = UsageSnapshot(
      statistics: [recent.id: UsageStatistics(useCount: 1, lastUsedAt: Date())],
      preferences: [favorite.id: CommandPreference(isFavorite: true, favoriteOrder: 0)]
    )
    let results = await RankingService().rank(
      query: "",
      candidates: [recent, unused, favorite],
      usage: usage
    )
    #expect(results.map(\.id) == [favorite.id, recent.id])
  }

  @Test func emptyQueryFrecencyDecaysAndFavoritesStayFirst() async {
    let now = Date(timeIntervalSince1970: 2_000_000_000)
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
    let results = await RankingService().rank(
      query: "",
      candidates: [oldFrequent, recent, favorite],
      usage: usage,
      now: now
    )
    #expect(results.map(\.id) == [favorite.id, recent.id, oldFrequent.id])
  }

  @Test func equalScoresUseTitleThenIdentifierForDeterministicOrdering() async {
    let first = candidate(id: "app.a", title: "Same")
    let second = candidate(id: "app.b", title: "Same")
    let results = await RankingService().rank(
      query: "same",
      candidates: [second, first],
      usage: UsageSnapshot()
    )
    #expect(results.map(\.id) == [first.id, second.id])
  }

  private func candidate(id: CommandID, title: String) -> SearchCandidate {
    SearchCandidate(
      command: CommandDescriptor(
        id: id,
        title: title,
        kind: .system(.openSettings),
        actions: [CommandActionDescriptor(id: "system.open-settings", title: "Open")]
      )
    )
  }
}
