import Foundation
import GRDB

public enum ScheduledUtilityKind: String, Hashable, Codable, Sendable {
  case timer
  case alarm
}

public struct ScheduledUtilityTimer: Identifiable, Hashable, Codable, Sendable {
  public let id: UUID
  public var kind: ScheduledUtilityKind
  public var title: String
  public var fireAt: Date
  public let createdAt: Date
  public var isEnabled: Bool

  public init(
    id: UUID = UUID(),
    kind: ScheduledUtilityKind,
    title: String,
    fireAt: Date,
    createdAt: Date = Date(),
    isEnabled: Bool = true
  ) {
    self.id = id
    self.kind = kind
    self.title = title
    self.fireAt = fireAt
    self.createdAt = createdAt
    self.isEnabled = isEnabled
  }
}

public struct TypingPracticeResult: Hashable, Codable, Sendable {
  public let wordsPerMinute: Double
  public let accuracy: Double
  public let duration: TimeInterval
  public let createdAt: Date

  public init(
    wordsPerMinute: Double,
    accuracy: Double,
    duration: TimeInterval,
    createdAt: Date = Date()
  ) {
    self.wordsPerMinute = wordsPerMinute
    self.accuracy = accuracy
    self.duration = duration
    self.createdAt = createdAt
  }
}

extension GRDBUsageRepository {
  public func scratchpadMarkdown() async throws -> String {
    try await database.read { db in
      try String.fetchOne(
        db, sql: "SELECT markdown FROM utility_scratchpad WHERE singleton_id = 1") ?? ""
    }
  }

  public func saveScratchpadMarkdown(_ markdown: String) async throws {
    try await database.write { db in
      try db.execute(
        sql: """
          INSERT INTO utility_scratchpad(singleton_id, markdown, updated_at)
          VALUES (1, ?, ?)
          ON CONFLICT(singleton_id) DO UPDATE SET
            markdown = excluded.markdown, updated_at = excluded.updated_at
          """,
        arguments: [markdown, Date().timeIntervalSince1970]
      )
    }
  }

  public func saveScheduledTimer(_ timer: ScheduledUtilityTimer) async throws {
    try await database.write { db in
      try db.execute(
        sql: """
          INSERT INTO scheduled_timers(id, kind, title, fire_at, created_at, is_enabled)
          VALUES (?, ?, ?, ?, ?, ?)
          ON CONFLICT(id) DO UPDATE SET title = excluded.title,
            fire_at = excluded.fire_at, is_enabled = excluded.is_enabled
          """,
        arguments: [
          timer.id.uuidString, timer.kind.rawValue, timer.title,
          timer.fireAt.timeIntervalSince1970, timer.createdAt.timeIntervalSince1970,
          timer.isEnabled,
        ]
      )
    }
  }

  public func activeScheduledTimers() async throws -> [ScheduledUtilityTimer] {
    try await database.read { db in
      try Row.fetchAll(
        db,
        sql: "SELECT * FROM scheduled_timers WHERE is_enabled = 1 ORDER BY fire_at"
      ).compactMap { row in
        guard let id = UUID(uuidString: row["id"]),
          let kind = ScheduledUtilityKind(rawValue: row["kind"])
        else { return nil }
        return ScheduledUtilityTimer(
          id: id,
          kind: kind,
          title: row["title"],
          fireAt: Date(timeIntervalSince1970: row["fire_at"]),
          createdAt: Date(timeIntervalSince1970: row["created_at"]),
          isEnabled: row["is_enabled"]
        )
      }
    }
  }

  public func finishScheduledTimer(id: UUID, firedAt: Date = Date()) async throws {
    try await database.write { db in
      let title = try String.fetchOne(
        db, sql: "SELECT title FROM scheduled_timers WHERE id = ?", arguments: [id.uuidString])
      try db.execute(
        sql: "UPDATE scheduled_timers SET is_enabled = 0 WHERE id = ?",
        arguments: [id.uuidString])
      if let title {
        try db.execute(
          sql: "INSERT INTO timer_history(timer_id, title, fired_at) VALUES (?, ?, ?)",
          arguments: [id.uuidString, title, firedAt.timeIntervalSince1970])
      }
    }
  }

  public func cancelScheduledTimer(id: UUID) async throws {
    try await database.write { db in
      try db.execute(
        sql: "UPDATE scheduled_timers SET is_enabled = 0 WHERE id = ?",
        arguments: [id.uuidString])
    }
  }

  public func saveTypingResult(_ result: TypingPracticeResult) async throws {
    try await database.write { db in
      try db.execute(
        sql: """
          INSERT INTO typing_results(words_per_minute, accuracy, duration, created_at)
          VALUES (?, ?, ?, ?)
          """,
        arguments: [
          result.wordsPerMinute, result.accuracy, result.duration,
          result.createdAt.timeIntervalSince1970,
        ]
      )
    }
  }
}
