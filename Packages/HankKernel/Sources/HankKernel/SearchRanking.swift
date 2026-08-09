import Foundation

public enum SearchNormalization {
  public static func normalize(_ value: String) -> String {
    value
      .folding(
        options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: .current
      )
      .trimmingCharacters(in: .whitespacesAndNewlines)
      .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
  }
}

public struct UsageStatistics: Hashable, Codable, Sendable {
  public let useCount: Int
  public let lastUsedAt: Date?

  public init(useCount: Int = 0, lastUsedAt: Date? = nil) {
    self.useCount = useCount
    self.lastUsedAt = lastUsedAt
  }
}

public struct CommandPreference: Hashable, Codable, Sendable {
  public let isFavorite: Bool
  public let favoriteOrder: Int?

  public init(isFavorite: Bool = false, favoriteOrder: Int? = nil) {
    self.isFavorite = isFavorite
    self.favoriteOrder = favoriteOrder
  }
}

public struct UsageSnapshot: Hashable, Codable, Sendable {
  public let statistics: [CommandID: UsageStatistics]
  public let querySelections: [String: [CommandID: Int]]
  public let preferences: [CommandID: CommandPreference]

  public init(
    statistics: [CommandID: UsageStatistics] = [:],
    querySelections: [String: [CommandID: Int]] = [:],
    preferences: [CommandID: CommandPreference] = [:]
  ) {
    self.statistics = statistics
    self.querySelections = querySelections
    self.preferences = preferences
  }
}

public protocol UsageRepository: Sendable {
  func snapshot() async throws -> UsageSnapshot
  func recordUse(commandID: CommandID, query: String, at date: Date) async throws
  func setFavorite(commandID: CommandID, isFavorite: Bool) async throws
}

public struct FuzzyMatch: Hashable, Sendable {
  public let score: Double
  public let offsets: [Int]
}

public enum FuzzyMatcher {
  public static func match(query: String, in target: String) -> FuzzyMatch? {
    let queryCharacters = Array(SearchNormalization.normalize(query))
    let targetCharacters = Array(SearchNormalization.normalize(target))
    guard !queryCharacters.isEmpty else {
      return FuzzyMatch(score: 0, offsets: [])
    }
    guard queryCharacters.count <= targetCharacters.count else { return nil }

    var offsets: [Int] = []
    var targetIndex = 0
    var score = 0.0
    var previousMatch: Int?

    for queryCharacter in queryCharacters {
      var matchIndex: Int?
      while targetIndex < targetCharacters.count {
        if targetCharacters[targetIndex] == queryCharacter {
          matchIndex = targetIndex
          break
        }
        targetIndex += 1
      }
      guard let foundIndex = matchIndex else { return nil }

      offsets.append(foundIndex)
      score += 12

      if foundIndex == 0 {
        score += 18
      } else if isBoundary(targetCharacters[foundIndex - 1]) {
        score += 14
      }

      if let previousMatch, foundIndex == previousMatch + 1 {
        score += 20
      } else {
        score -= Double(max(0, foundIndex - (previousMatch ?? -1) - 1)) * 0.7
      }

      previousMatch = foundIndex
      targetIndex = foundIndex + 1
    }

    score -= Double(max(0, targetCharacters.count - queryCharacters.count)) * 0.08
    return FuzzyMatch(score: score, offsets: offsets)
  }

  private static func isBoundary(_ character: Character) -> Bool {
    character.isWhitespace || character.isPunctuation || character.isSymbol
  }
}

public actor RankingService {
  public init() {}

  public func rank(
    query: String,
    candidates: [SearchCandidate],
    usage: UsageSnapshot,
    now: Date = Date(),
    limit: Int = 50
  ) -> [RankedResult] {
    let normalizedQuery = SearchNormalization.normalize(query)
    if normalizedQuery.isEmpty {
      return emptyQueryResults(candidates: candidates, usage: usage, now: now, limit: limit)
    }

    let learnedSelections = usage.querySelections[normalizedQuery] ?? [:]
    var ranked: [RankedResult] = []
    ranked.reserveCapacity(min(candidates.count, limit * 3))

    for candidate in candidates {
      let titleMatch = FuzzyMatcher.match(query: normalizedQuery, in: candidate.normalizedTitle)
      var bestMatch = titleMatch
      var baseScore = titleMatch?.score ?? -.infinity

      if candidate.normalizedTitle.hasPrefix(normalizedQuery), titleMatch != nil {
        baseScore += 45
      }

      for keyword in candidate.normalizedKeywords {
        if let keywordMatch = FuzzyMatcher.match(query: normalizedQuery, in: keyword) {
          let discounted = keywordMatch.score * 0.6
          if discounted > baseScore {
            baseScore = discounted
            bestMatch = FuzzyMatch(score: discounted, offsets: [])
          }
        }
      }

      if candidate.normalizedAliases.contains(normalizedQuery) {
        baseScore = 20_000
        bestMatch = FuzzyMatch(score: baseScore, offsets: [])
      }

      guard baseScore.isFinite, let bestMatch else { continue }

      let statistics = usage.statistics[candidate.id] ?? UsageStatistics()
      let daysSinceUse =
        statistics.lastUsedAt.map {
          max(0, now.timeIntervalSince($0) / 86_400)
        } ?? 365
      let decay = Foundation.exp(-daysSinceUse / 30)
      let frecencyMultiplier = 1 + Foundation.log1p(Double(statistics.useCount)) * decay * 0.35
      var finalScore = baseScore * frecencyMultiplier
      finalScore += Double(learnedSelections[candidate.id] ?? 0) * 10_000

      let isFavorite = usage.preferences[candidate.id]?.isFavorite ?? false
      if isFavorite {
        finalScore += 75
      }

      ranked.append(
        RankedResult(
          command: candidate.command,
          score: finalScore,
          matchedCharacterOffsets: bestMatch.offsets,
          isFavorite: isFavorite
        )
      )
    }

    return
      ranked
      .sorted(by: deterministicOrder)
      .prefix(limit)
      .map { $0 }
  }

  private func emptyQueryResults(
    candidates: [SearchCandidate],
    usage: UsageSnapshot,
    now: Date,
    limit: Int
  ) -> [RankedResult] {
    let ranked = candidates.compactMap { candidate -> (result: RankedResult, favoriteOrder: Int)? in
      let preference = usage.preferences[candidate.id] ?? CommandPreference()
      let statistics = usage.statistics[candidate.id] ?? UsageStatistics()
      guard preference.isFavorite || statistics.useCount > 0 else { return nil }

      let daysSinceUse =
        statistics.lastUsedAt.map {
          max(0, now.timeIntervalSince($0) / 86_400)
        } ?? 365
      let recency = Foundation.exp(-daysSinceUse / 30)
      let frecency = recency * 10_000 + Foundation.log1p(Double(statistics.useCount)) * 100
      let score = (preference.isFavorite ? 1_000_000 : 0) + frecency
      let result = RankedResult(
        command: candidate.command,
        score: score,
        matchedCharacterOffsets: [],
        isFavorite: preference.isFavorite
      )
      return (result, preference.favoriteOrder ?? Int.max)
    }

    return ranked.sorted { lhs, rhs in
      if lhs.result.isFavorite != rhs.result.isFavorite {
        return lhs.result.isFavorite
      }
      if lhs.result.isFavorite, lhs.favoriteOrder != rhs.favoriteOrder {
        return lhs.favoriteOrder < rhs.favoriteOrder
      }
      return deterministicOrder(lhs.result, rhs.result)
    }
    .prefix(limit)
    .map(\.result)
  }

  private func deterministicOrder(_ lhs: RankedResult, _ rhs: RankedResult) -> Bool {
    if lhs.score != rhs.score { return lhs.score > rhs.score }
    let titleOrder = lhs.command.title.localizedStandardCompare(rhs.command.title)
    if titleOrder != .orderedSame { return titleOrder == .orderedAscending }
    return lhs.id.rawValue < rhs.id.rawValue
  }
}
