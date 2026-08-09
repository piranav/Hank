import Foundation
import GRDB
import HankKernel

public actor GRDBUsageRepository: UsageRepository {
  let database: DatabaseQueue

  public init(databaseURL: URL) throws {
    try Self.backUpBeforeCompletionMigrations(databaseURL: databaseURL)
    database = try DatabaseQueue(path: databaseURL.path)
    try Self.makeMigrator().migrate(database)
  }

  public init(inMemoryNamed name: String = "HankTests") throws {
    database = try DatabaseQueue(named: name)
    try Self.makeMigrator().migrate(database)
  }

  public func snapshot() async throws -> UsageSnapshot {
    try await database.read { db in
      let usageRows = try Row.fetchAll(
        db,
        sql: "SELECT command_id, use_count, last_used_at FROM command_usage"
      )
      var statistics: [CommandID: UsageStatistics] = [:]
      statistics.reserveCapacity(usageRows.count)
      for row in usageRows {
        let commandID = CommandID(rawValue: row["command_id"])
        let timestamp: Double? = row["last_used_at"]
        statistics[commandID] = UsageStatistics(
          useCount: row["use_count"],
          lastUsedAt: timestamp.map(Date.init(timeIntervalSince1970:))
        )
      }

      let learningRows = try Row.fetchAll(
        db,
        sql: "SELECT query_norm, command_id, selection_count FROM query_learning"
      )
      var selections: [String: [CommandID: Int]] = [:]
      for row in learningRows {
        let query: String = row["query_norm"]
        let commandID = CommandID(rawValue: row["command_id"])
        selections[query, default: [:]][commandID] = row["selection_count"]
      }

      let preferenceRows = try Row.fetchAll(
        db,
        sql: "SELECT command_id, is_favorite, favorite_order FROM command_preferences"
      )
      var preferences: [CommandID: CommandPreference] = [:]
      preferences.reserveCapacity(preferenceRows.count)
      for row in preferenceRows {
        let commandID = CommandID(rawValue: row["command_id"])
        preferences[commandID] = CommandPreference(
          isFavorite: row["is_favorite"],
          favoriteOrder: row["favorite_order"]
        )
      }

      return UsageSnapshot(
        statistics: statistics,
        querySelections: selections,
        preferences: preferences
      )
    }
  }

  public func recordUse(commandID: CommandID, query: String, at date: Date = Date()) async throws {
    let normalizedQuery = SearchNormalization.normalize(query)
    try await database.write { db in
      try db.execute(
        sql: """
          INSERT INTO command_usage(command_id, use_count, last_used_at)
          VALUES (?, 1, ?)
          ON CONFLICT(command_id) DO UPDATE SET
              use_count = use_count + 1,
              last_used_at = excluded.last_used_at
          """,
        arguments: [commandID.rawValue, date.timeIntervalSince1970]
      )

      guard !normalizedQuery.isEmpty else { return }
      try db.execute(
        sql: """
          INSERT INTO query_learning(query_norm, command_id, selection_count)
          VALUES (?, ?, 1)
          ON CONFLICT(query_norm, command_id) DO UPDATE SET
              selection_count = selection_count + 1
          """,
        arguments: [normalizedQuery, commandID.rawValue]
      )
    }
  }

  public func setFavorite(commandID: CommandID, isFavorite: Bool) async throws {
    try await database.write { db in
      let nextOrder: Int?
      if isFavorite {
        let currentMax =
          try Int.fetchOne(
            db,
            sql: "SELECT MAX(favorite_order) FROM command_preferences WHERE is_favorite = 1"
          ) ?? -1
        nextOrder = currentMax + 1
      } else {
        nextOrder = nil
      }

      try db.execute(
        sql: """
          INSERT INTO command_preferences(command_id, is_favorite, favorite_order)
          VALUES (?, ?, ?)
          ON CONFLICT(command_id) DO UPDATE SET
              is_favorite = excluded.is_favorite,
              favorite_order = excluded.favorite_order
          """,
        arguments: [commandID.rawValue, isFavorite, nextOrder]
      )
    }
  }

  public func appliedMigrationIdentifiers() async throws -> [String] {
    try await database.read { db in
      try String.fetchAll(db, sql: "SELECT identifier FROM grdb_migrations ORDER BY rowid")
    }
  }

  public static func makeMigrator() -> DatabaseMigrator {
    var migrator = DatabaseMigrator()
    migrator.registerMigration("v1.launcher_usage") { db in
      try db.create(table: "command_usage") { table in
        table.column("command_id", .text).primaryKey()
        table.column("use_count", .integer).notNull().defaults(to: 0)
        table.column("last_used_at", .double)
      }

      try db.create(table: "query_learning") { table in
        table.column("query_norm", .text).notNull()
        table.column("command_id", .text).notNull()
        table.column("selection_count", .integer).notNull().defaults(to: 0)
        table.primaryKey(["query_norm", "command_id"])
      }

      try db.create(table: "command_preferences") { table in
        table.column("command_id", .text).primaryKey()
        table.column("is_favorite", .boolean).notNull().defaults(to: false)
        table.column("favorite_order", .integer)
      }

      try db.create(
        index: "command_preferences_favorite_order",
        on: "command_preferences",
        columns: ["is_favorite", "favorite_order"]
      )
    }
    migrator.registerMigration("v2.command_customization") { db in
      try db.create(table: "command_customizations") { table in
        table.column("command_id", .text).primaryKey()
        table.column("is_enabled", .boolean).notNull().defaults(to: true)
        table.column("alias", .text)
        table.column("alias_norm", .text).unique(onConflict: .abort)
        table.column("hotkey_key_code", .integer)
        table.column("hotkey_modifiers", .integer)
      }
    }
    migrator.registerMigration("v3.clipboard") { db in
      try db.create(table: "clipboard_items") { table in
        table.column("id", .text).primaryKey()
        table.column("content_kind", .text).notNull()
        table.column("text_content", .text)
        table.column("recognized_text", .text)
        table.column("image_filename", .text)
        table.column("file_urls_json", .blob)
        table.column("content_hash", .text).notNull().unique(onConflict: .replace)
        table.column("source_bundle_id", .text)
        table.column("source_app_name", .text)
        table.column("captured_at", .double).notNull()
        table.column("is_pinned", .boolean).notNull().defaults(to: false)
      }
      try db.create(
        index: "clipboard_items_captured_at",
        on: "clipboard_items",
        columns: ["is_pinned", "captured_at"]
      )
      try db.create(table: "clipboard_exclusions") { table in
        table.column("bundle_id", .text).primaryKey()
        table.column("display_name", .text).notNull()
      }
      try db.execute(
        sql: """
          CREATE VIRTUAL TABLE clipboard_fts USING fts5(
            item_id UNINDEXED,
            text_content,
            recognized_text,
            tokenize = 'unicode61 remove_diacritics 2'
          )
          """
      )
      for (bundleID, name) in [
        ("com.apple.Passwords", "Passwords"),
        ("com.apple.keychainaccess", "Keychain Access"),
        ("com.agilebits.onepassword7", "1Password"),
        ("com.1password.1password", "1Password"),
        ("com.bitwarden.desktop", "Bitwarden"),
      ] {
        try db.execute(
          sql: "INSERT OR IGNORE INTO clipboard_exclusions(bundle_id, display_name) VALUES (?, ?)",
          arguments: [bundleID, name]
        )
      }
    }
    migrator.registerMigration("v4.calculator_history") { db in
      try db.create(table: "calculator_history") { table in
        table.autoIncrementedPrimaryKey("id")
        table.column("expression", .text).notNull()
        table.column("result", .text).notNull()
        table.column("created_at", .double).notNull()
        table.column("rate_date", .text)
      }
    }
    migrator.registerMigration("v5.quicklinks") { db in
      try db.create(table: "quicklinks") { table in
        table.column("id", .text).primaryKey()
        table.column("name", .text).notNull()
        table.column("template", .text).notNull()
        table.column("icon_name", .text)
        table.column("browser_bundle_id", .text)
        table.column("is_enabled", .boolean).notNull().defaults(to: true)
        table.column("sort_order", .integer).notNull()
        table.column("is_builtin", .boolean).notNull().defaults(to: false)
      }
      let defaults = [
        ("google", "Google", "https://www.google.com/search?q={query}", "globe"),
        ("duckduckgo", "DuckDuckGo", "https://duckduckgo.com/?q={query}", "hand.raised"),
        (
          "github", "GitHub", "https://github.com/search?q={query}",
          "chevron.left.forwardslash.chevron.right"
        ),
        (
          "youtube", "YouTube", "https://www.youtube.com/results?search_query={query}",
          "play.rectangle"
        ),
        (
          "wikipedia", "Wikipedia", "https://en.wikipedia.org/w/index.php?search={query}",
          "book.closed"
        ),
        ("npm", "npm", "https://www.npmjs.com/search?q={query}", "shippingbox"),
        ("mdn", "MDN", "https://developer.mozilla.org/en-US/search?q={query}", "curlybraces"),
        (
          "stackoverflow", "Stack Overflow", "https://stackoverflow.com/search?q={query}",
          "questionmark.bubble"
        ),
      ]
      for (order, quicklink) in defaults.enumerated() {
        try db.execute(
          sql: """
            INSERT INTO quicklinks(
              id, name, template, icon_name, is_enabled, sort_order, is_builtin
            ) VALUES (?, ?, ?, ?, 1, ?, 1)
            """,
          arguments: [quicklink.0, quicklink.1, quicklink.2, quicklink.3, order]
        )
      }
    }
    migrator.registerMigration("v6.emoji_and_color") { db in
      try db.create(table: "emoji_recents") { table in
        table.column("emoji", .text).primaryKey()
        table.column("use_count", .integer).notNull().defaults(to: 1)
        table.column("last_used_at", .double).notNull()
      }
      try db.create(table: "color_history") { table in
        table.column("hex", .text).primaryKey()
        table.column("last_used_at", .double).notNull()
      }
    }
    migrator.registerMigration("v7.snippets") { db in
      try db.create(table: "snippet_folders") { table in
        table.column("id", .text).primaryKey()
        table.column("name", .text).notNull()
        table.column("sort_order", .integer).notNull().defaults(to: 0)
      }
      try db.create(table: "snippets") { table in
        table.column("id", .text).primaryKey()
        table.column("folder_id", .text).references("snippet_folders", onDelete: .setNull)
        table.column("name", .text).notNull()
        table.column("keyword", .text).notNull().collate(.nocase).unique(onConflict: .abort)
        table.column("body", .text).notNull()
        table.column("is_enabled", .boolean).notNull().defaults(to: true)
        table.column("created_at", .double).notNull()
        table.column("updated_at", .double).notNull()
      }
      try db.create(table: "snippet_app_exclusions") { table in
        table.column("snippet_id", .text).notNull().references("snippets", onDelete: .cascade)
        table.column("bundle_id", .text).notNull()
        table.primaryKey(["snippet_id", "bundle_id"])
      }
    }
    migrator.registerMigration("v8.window_layouts") { db in
      try db.create(table: "window_layouts") { table in
        table.column("id", .text).primaryKey()
        table.column("name", .text).notNull()
        table.column("name_norm", .text).notNull().unique(onConflict: .abort)
        table.column("is_multi", .boolean).notNull().defaults(to: false)
        table.column("created_at", .double).notNull()
        table.column("updated_at", .double).notNull()
      }
      try db.create(table: "window_layout_slots") { table in
        table.column("id", .text).primaryKey()
        table.column("layout_id", .text).notNull()
          .references("window_layouts", onDelete: .cascade)
        table.column("sort_order", .integer).notNull().defaults(to: 0)
        table.column("bundle_id", .text)
        table.column("title_pattern", .text)
        table.column("x", .double).notNull()
        table.column("y", .double).notNull()
        table.column("width", .double).notNull()
        table.column("height", .double).notNull()
        table.column("display_uuid", .text)
      }
      try db.create(
        index: "window_layout_slots_layout_order",
        on: "window_layout_slots",
        columns: ["layout_id", "sort_order"]
      )
    }
    migrator.registerMigration("v9.ai_providers") { db in
      try db.create(table: "ai_providers") { table in
        table.column("id", .text).primaryKey()
        table.column("kind", .text).notNull()
        table.column("display_name", .text).notNull()
        table.column("base_url", .text).notNull()
        table.column("is_enabled", .boolean).notNull().defaults(to: false)
        table.column("default_model_id", .text)
        table.column("organization_id", .text)
        table.column("project_id", .text)
        table.column("secret_header_names_json", .blob).notNull()
        table.column("request_timeout", .double).notNull().defaults(to: 60)
        table.column("allows_insecure_http", .boolean).notNull().defaults(to: false)
        table.column("updated_at", .double).notNull()
      }
      try db.create(table: "ai_model_cache") { table in
        table.column("provider_id", .text).notNull()
          .references("ai_providers", onDelete: .cascade)
        table.column("model_id", .text).notNull()
        table.column("descriptor_json", .blob).notNull()
        table.column("fetched_at", .double).notNull()
        table.primaryKey(["provider_id", "model_id"])
      }
      try db.create(
        index: "ai_model_cache_provider_fetched",
        on: "ai_model_cache",
        columns: ["provider_id", "fetched_at"]
      )
    }
    migrator.registerMigration("v10.ai_history") { db in
      try db.create(table: "ai_conversations") { table in
        table.column("id", .text).primaryKey()
        table.column("title", .text).notNull()
        table.column("provider_id", .text).notNull()
        table.column("model_id", .text).notNull()
        table.column("system_prompt", .text)
        table.column("created_at", .double).notNull()
        table.column("updated_at", .double).notNull()
      }
      try db.create(
        index: "ai_conversations_updated",
        on: "ai_conversations",
        columns: ["updated_at"]
      )
      try db.create(table: "ai_messages") { table in
        table.column("id", .text).primaryKey()
        table.column("conversation_id", .text).notNull()
          .references("ai_conversations", onDelete: .cascade)
        table.column("parent_message_id", .text)
        table.column("role", .text).notNull()
        table.column("text_content", .text).notNull()
        table.column("provider_id", .text)
        table.column("model_id", .text)
        table.column("status", .text).notNull()
        table.column("input_tokens", .integer).notNull().defaults(to: 0)
        table.column("output_tokens", .integer).notNull().defaults(to: 0)
        table.column("cached_input_tokens", .integer).notNull().defaults(to: 0)
        table.column("error_summary", .text)
        table.column("created_at", .double).notNull()
      }
      try db.create(
        index: "ai_messages_conversation_created",
        on: "ai_messages",
        columns: ["conversation_id", "created_at"]
      )
      try db.create(table: "ai_attachments") { table in
        table.column("id", .text).primaryKey()
        table.column("message_id", .text).notNull().references("ai_messages", onDelete: .cascade)
        table.column("kind", .text).notNull()
        table.column("display_name", .text).notNull()
        table.column("source_url", .text)
        table.column("local_path", .text)
        table.column("media_type", .text)
        table.column("byte_count", .integer).notNull().defaults(to: 0)
        table.column("created_at", .double).notNull()
      }
      try db.execute(
        sql: """
          CREATE VIRTUAL TABLE ai_message_fts USING fts5(
            message_id UNINDEXED,
            conversation_id UNINDEXED,
            text_content,
            tokenize = 'unicode61 remove_diacritics 2'
          )
          """
      )
    }
    migrator.registerMigration("v11.ai_commands_and_presets") { db in
      try db.create(table: "ai_commands") { table in
        table.column("id", .text).primaryKey()
        table.column("name", .text).notNull()
        table.column("name_norm", .text).notNull().unique(onConflict: .abort)
        table.column("prompt", .text).notNull()
        table.column("system_prompt", .text)
        table.column("provider_id", .text)
        table.column("model_id", .text)
        table.column("output_mode", .text).notNull()
        table.column("is_enabled", .boolean).notNull().defaults(to: true)
        table.column("created_at", .double).notNull()
        table.column("updated_at", .double).notNull()
      }
      try db.create(table: "ai_presets") { table in
        table.column("id", .text).primaryKey()
        table.column("name", .text).notNull()
        table.column("name_norm", .text).notNull().unique(onConflict: .abort)
        table.column("provider_id", .text).notNull()
        table.column("model_id", .text).notNull()
        table.column("system_prompt", .text)
        table.column("temperature", .double)
        table.column("tools_json", .blob).notNull()
        table.column("default_context_json", .blob).notNull()
        table.column("created_at", .double).notNull()
        table.column("updated_at", .double).notNull()
      }
    }
    migrator.registerMigration("v12.snippet_completion") { db in
      try db.alter(table: "snippets") { table in
        table.add(column: "expansion_mode", .text).notNull().defaults(to: "delimiter")
        table.add(column: "use_count", .integer).notNull().defaults(to: 0)
        table.add(column: "argument_defaults_json", .blob)
      }
    }
    migrator.registerMigration("v13.utility_documents_and_timers") { db in
      try db.create(table: "utility_scratchpad") { table in
        table.column("singleton_id", .integer).primaryKey().check { $0 == 1 }
        table.column("markdown", .text).notNull().defaults(to: "")
        table.column("updated_at", .double).notNull()
      }
      try db.create(table: "scheduled_timers") { table in
        table.column("id", .text).primaryKey()
        table.column("kind", .text).notNull()
        table.column("title", .text).notNull()
        table.column("fire_at", .double).notNull()
        table.column("created_at", .double).notNull()
        table.column("is_enabled", .boolean).notNull().defaults(to: true)
      }
      try db.create(
        index: "scheduled_timers_fire_at",
        on: "scheduled_timers",
        columns: ["is_enabled", "fire_at"]
      )
      try db.create(table: "timer_history") { table in
        table.autoIncrementedPrimaryKey("id")
        table.column("timer_id", .text).notNull()
        table.column("title", .text).notNull()
        table.column("fired_at", .double).notNull()
      }
      try db.create(table: "typing_results") { table in
        table.autoIncrementedPrimaryKey("id")
        table.column("words_per_minute", .double).notNull()
        table.column("accuracy", .double).notNull()
        table.column("duration", .double).notNull()
        table.column("created_at", .double).notNull()
      }
    }
    migrator.registerMigration("v14.ai_provider_controls") { db in
      try db.alter(table: "ai_providers") { table in
        table.add(column: "api_style", .text).notNull().defaults(to: "automatic")
        table.add(column: "proxy_metadata_json", .blob)
        table.add(column: "non_secret_headers_json", .blob)
      }
    }
    migrator.registerMigration("v15.ai_message_parts") { db in
      try db.alter(table: "ai_messages") { table in
        table.add(column: "branch_id", .text)
        table.add(column: "branch_parent_message_id", .text)
      }
      try db.create(table: "ai_message_parts") { table in
        table.column("id", .text).primaryKey()
        table.column("message_id", .text).notNull()
          .references("ai_messages", onDelete: .cascade)
        table.column("sort_order", .integer).notNull()
        table.column("kind", .text).notNull()
        table.column("text_content", .text)
        table.column("display_name", .text)
        table.column("local_path", .text)
        table.column("media_type", .text)
        table.column("byte_count", .integer).notNull().defaults(to: 0)
        table.column("is_sensitive_summary", .boolean).notNull().defaults(to: false)
      }
      try db.create(
        index: "ai_message_parts_message_order",
        on: "ai_message_parts",
        columns: ["message_id", "sort_order"]
      )
    }
    return migrator
  }

  private static func backUpBeforeCompletionMigrations(databaseURL: URL) throws {
    let fileManager = FileManager.default
    guard fileManager.fileExists(atPath: databaseURL.path) else { return }
    let source = try DatabaseQueue(path: databaseURL.path)
    let migrations = (try? source.read { db in
      try String.fetchAll(db, sql: "SELECT identifier FROM grdb_migrations")
    }) ?? []
    guard !migrations.contains("v12.snippet_completion") else { return }
    let backupURL = databaseURL.deletingLastPathComponent()
      .appending(path: "Hank.pre-v12.backup.sqlite")
    guard !fileManager.fileExists(atPath: backupURL.path) else { return }
    let destination = try DatabaseQueue(path: backupURL.path)
    try source.backup(to: destination)
  }
}
