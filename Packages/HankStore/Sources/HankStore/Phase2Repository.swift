import Foundation
import GRDB
import HankAX
import HankKernel

public struct CommandCustomization: Hashable, Codable, Sendable {
  public let commandID: CommandID
  public var isEnabled: Bool
  public var alias: String?
  public var hotKey: HotKey?

  public init(
    commandID: CommandID,
    isEnabled: Bool = true,
    alias: String? = nil,
    hotKey: HotKey? = nil
  ) {
    self.commandID = commandID
    self.isEnabled = isEnabled
    self.alias = alias
    self.hotKey = hotKey
  }
}

public enum ClipboardContentKind: String, Codable, Sendable {
  case text
  case image
  case files
}

public struct StoredClipboardItem: Identifiable, Hashable, Codable, Sendable {
  public let id: String
  public let kind: ClipboardContentKind
  public let text: String?
  public let recognizedText: String?
  public let imageFilename: String?
  public let fileURLs: [URL]
  public let contentHash: String
  public let sourceBundleIdentifier: String?
  public let sourceApplicationName: String?
  public let capturedAt: Date
  public let isPinned: Bool

  public init(
    id: String = UUID().uuidString,
    kind: ClipboardContentKind,
    text: String? = nil,
    recognizedText: String? = nil,
    imageFilename: String? = nil,
    fileURLs: [URL] = [],
    contentHash: String,
    sourceBundleIdentifier: String? = nil,
    sourceApplicationName: String? = nil,
    capturedAt: Date = Date(),
    isPinned: Bool = false
  ) {
    self.id = id
    self.kind = kind
    self.text = text
    self.recognizedText = recognizedText
    self.imageFilename = imageFilename
    self.fileURLs = fileURLs
    self.contentHash = contentHash
    self.sourceBundleIdentifier = sourceBundleIdentifier
    self.sourceApplicationName = sourceApplicationName
    self.capturedAt = capturedAt
    self.isPinned = isPinned
  }
}

public struct CalculatorHistoryEntry: Identifiable, Hashable, Codable, Sendable {
  public let id: Int64
  public let expression: String
  public let result: String
  public let createdAt: Date
  public let rateDate: String?
}

public struct Quicklink: Identifiable, Hashable, Codable, Sendable {
  public let id: String
  public var name: String
  public var template: String
  public var iconName: String?
  public var browserBundleIdentifier: String?
  public var isEnabled: Bool
  public var sortOrder: Int
  public var isBuiltin: Bool

  public init(
    id: String = UUID().uuidString,
    name: String,
    template: String,
    iconName: String? = nil,
    browserBundleIdentifier: String? = nil,
    isEnabled: Bool = true,
    sortOrder: Int = 0,
    isBuiltin: Bool = false
  ) {
    self.id = id
    self.name = name
    self.template = template
    self.iconName = iconName
    self.browserBundleIdentifier = browserBundleIdentifier
    self.isEnabled = isEnabled
    self.sortOrder = sortOrder
    self.isBuiltin = isBuiltin
  }
}

public struct Snippet: Identifiable, Hashable, Codable, Sendable {
  public let id: String
  public var folderID: String?
  public var name: String
  public var keyword: String
  public var body: String
  public var isEnabled: Bool
  public let createdAt: Date
  public var updatedAt: Date

  public init(
    id: String = UUID().uuidString,
    folderID: String? = nil,
    name: String,
    keyword: String,
    body: String,
    isEnabled: Bool = true,
    createdAt: Date = Date(),
    updatedAt: Date = Date()
  ) {
    self.id = id
    self.folderID = folderID
    self.name = name
    self.keyword = keyword
    self.body = body
    self.isEnabled = isEnabled
    self.createdAt = createdAt
    self.updatedAt = updatedAt
  }
}

public struct SnippetFolder: Identifiable, Hashable, Codable, Sendable {
  public let id: String
  public var name: String
  public var sortOrder: Int

  public init(id: String = UUID().uuidString, name: String, sortOrder: Int = 0) {
    self.id = id
    self.name = name
    self.sortOrder = sortOrder
  }
}

public enum HankStoreError: LocalizedError, Sendable {
  case duplicateAlias(String)
  case duplicateSnippetKeyword(String)
  case duplicateWindowLayoutName(String)
  case duplicateSnippetFolderName(String)

  public var errorDescription: String? {
    switch self {
    case .duplicateAlias(let alias): "The alias “\(alias)” is already assigned."
    case .duplicateSnippetKeyword(let keyword):
      "The snippet keyword “\(keyword)” is already in use."
    case .duplicateWindowLayoutName(let name):
      "A window layout named “\(name)” already exists."
    case .duplicateSnippetFolderName(let name):
      "A snippet folder named “\(name)” already exists."
    }
  }
}

extension GRDBUsageRepository {
  public func snippetFolders() async throws -> [SnippetFolder] {
    try await database.read { db in
      try Row.fetchAll(
        db,
        sql: "SELECT * FROM snippet_folders ORDER BY sort_order, name COLLATE NOCASE"
      ).map { row in
        SnippetFolder(id: row["id"], name: row["name"], sortOrder: row["sort_order"])
      }
    }
  }

  public func saveSnippetFolder(_ folder: SnippetFolder) async throws {
    let name = folder.name.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !name.isEmpty else { throw HankStoreError.duplicateSnippetFolderName(folder.name) }
    try await database.write { db in
      let duplicate = try Int.fetchOne(
        db,
        sql: "SELECT COUNT(*) FROM snippet_folders WHERE id <> ? AND name = ? COLLATE NOCASE",
        arguments: [folder.id, name]
      ) ?? 0
      guard duplicate == 0 else { throw HankStoreError.duplicateSnippetFolderName(name) }
      try db.execute(
        sql: """
          INSERT INTO snippet_folders(id, name, sort_order) VALUES (?, ?, ?)
          ON CONFLICT(id) DO UPDATE SET name = excluded.name, sort_order = excluded.sort_order
          """,
        arguments: [folder.id, name, folder.sortOrder]
      )
    }
  }

  public func deleteSnippetFolder(id: String) async throws {
    try await database.write { db in
      try db.execute(sql: "DELETE FROM snippet_folders WHERE id = ?", arguments: [id])
    }
  }

  public func commandCustomizations() async throws -> [CommandID: CommandCustomization] {
    try await database.read { db in
      let rows = try Row.fetchAll(db, sql: "SELECT * FROM command_customizations")
      return Dictionary(
        uniqueKeysWithValues: rows.map { row in
          let id = CommandID(rawValue: row["command_id"])
          let keyCode: Int? = row["hotkey_key_code"]
          let modifiers: UInt32? = row["hotkey_modifiers"]
          let hotKey = keyCode.flatMap { code in
            modifiers.map {
              HotKey(keyCode: UInt32(code), modifiers: HotKeyModifiers(rawValue: $0))
            }
          }
          return (
            id,
            CommandCustomization(
              commandID: id,
              isEnabled: row["is_enabled"],
              alias: row["alias"],
              hotKey: hotKey
            )
          )
        })
    }
  }

  public func saveCommandCustomization(_ customization: CommandCustomization) async throws {
    let alias = customization.alias?.trimmingCharacters(in: .whitespacesAndNewlines)
    let normalizedAlias = alias.flatMap {
      let normalized = SearchNormalization.normalize($0)
      return normalized.isEmpty ? nil : normalized
    }
    do {
      try await database.write { db in
        try db.execute(
          sql: """
            INSERT INTO command_customizations(
              command_id, is_enabled, alias, alias_norm, hotkey_key_code, hotkey_modifiers
            ) VALUES (?, ?, ?, ?, ?, ?)
            ON CONFLICT(command_id) DO UPDATE SET
              is_enabled = excluded.is_enabled,
              alias = excluded.alias,
              alias_norm = excluded.alias_norm,
              hotkey_key_code = excluded.hotkey_key_code,
              hotkey_modifiers = excluded.hotkey_modifiers
            """,
          arguments: [
            customization.commandID.rawValue,
            customization.isEnabled,
            alias,
            normalizedAlias,
            customization.hotKey.map { Int($0.keyCode) },
            customization.hotKey?.modifiers.rawValue,
          ]
        )
      }
    } catch  where normalizedAlias != nil {
      throw HankStoreError.duplicateAlias(alias ?? "")
    }
  }

  public func addCalculation(
    expression: String,
    result: String,
    rateDate: String? = nil,
    at date: Date = Date()
  ) async throws {
    try await database.write { db in
      try db.execute(
        sql: """
          INSERT INTO calculator_history(expression, result, created_at, rate_date)
          VALUES (?, ?, ?, ?)
          """,
        arguments: [expression, result, date.timeIntervalSince1970, rateDate]
      )
    }
  }

  public func calculatorHistory(limit: Int = 100) async throws -> [CalculatorHistoryEntry] {
    try await database.read { db in
      try Row.fetchAll(
        db,
        sql: """
          SELECT id, expression, result, created_at, rate_date
          FROM calculator_history ORDER BY created_at DESC LIMIT ?
          """,
        arguments: [limit]
      ).map { row in
        CalculatorHistoryEntry(
          id: row["id"],
          expression: row["expression"],
          result: row["result"],
          createdAt: Date(timeIntervalSince1970: row["created_at"]),
          rateDate: row["rate_date"]
        )
      }
    }
  }

  public func quicklinks() async throws -> [Quicklink] {
    try await database.read { db in
      try Row.fetchAll(db, sql: "SELECT * FROM quicklinks ORDER BY sort_order, name").map {
        row in
        Quicklink(
          id: row["id"],
          name: row["name"],
          template: row["template"],
          iconName: row["icon_name"],
          browserBundleIdentifier: row["browser_bundle_id"],
          isEnabled: row["is_enabled"],
          sortOrder: row["sort_order"],
          isBuiltin: row["is_builtin"]
        )
      }
    }
  }

  public func saveQuicklink(_ quicklink: Quicklink) async throws {
    try await database.write { db in
      try db.execute(
        sql: """
          INSERT INTO quicklinks(
            id, name, template, icon_name, browser_bundle_id, is_enabled, sort_order, is_builtin
          ) VALUES (?, ?, ?, ?, ?, ?, ?, ?)
          ON CONFLICT(id) DO UPDATE SET
            name = excluded.name,
            template = excluded.template,
            icon_name = excluded.icon_name,
            browser_bundle_id = excluded.browser_bundle_id,
            is_enabled = excluded.is_enabled,
            sort_order = excluded.sort_order
          """,
        arguments: [
          quicklink.id, quicklink.name, quicklink.template, quicklink.iconName,
          quicklink.browserBundleIdentifier, quicklink.isEnabled, quicklink.sortOrder,
          quicklink.isBuiltin,
        ]
      )
    }
  }

  public func deleteQuicklink(id: String) async throws {
    try await database.write { db in
      try db.execute(sql: "DELETE FROM quicklinks WHERE id = ?", arguments: [id])
    }
  }

  public func clipboardExclusions() async throws -> [String: String] {
    try await database.read { db in
      Dictionary(
        uniqueKeysWithValues: try Row.fetchAll(db, sql: "SELECT * FROM clipboard_exclusions").map {
          ($0["bundle_id"], $0["display_name"])
        })
    }
  }

  public func setClipboardExclusion(
    bundleIdentifier: String,
    displayName: String,
    excluded: Bool
  ) async throws {
    try await database.write { db in
      if excluded {
        try db.execute(
          sql: """
            INSERT INTO clipboard_exclusions(bundle_id, display_name) VALUES (?, ?)
            ON CONFLICT(bundle_id) DO UPDATE SET display_name = excluded.display_name
            """,
          arguments: [bundleIdentifier, displayName]
        )
      } else {
        try db.execute(
          sql: "DELETE FROM clipboard_exclusions WHERE bundle_id = ?",
          arguments: [bundleIdentifier]
        )
      }
    }
  }

  public func saveClipboardItem(_ item: StoredClipboardItem) async throws {
    let fileData = item.fileURLs.isEmpty ? nil : try JSONEncoder().encode(item.fileURLs)
    try await database.write { db in
      if let oldID = try String.fetchOne(
        db,
        sql: "SELECT id FROM clipboard_items WHERE content_hash = ?",
        arguments: [item.contentHash]
      ) {
        try db.execute(sql: "DELETE FROM clipboard_fts WHERE item_id = ?", arguments: [oldID])
      }
      try db.execute(
        sql: """
          INSERT INTO clipboard_items(
            id, content_kind, text_content, recognized_text, image_filename, file_urls_json,
            content_hash, source_bundle_id, source_app_name, captured_at, is_pinned
          ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
          ON CONFLICT(content_hash) DO UPDATE SET
            text_content = excluded.text_content,
            recognized_text = excluded.recognized_text,
            image_filename = excluded.image_filename,
            file_urls_json = excluded.file_urls_json,
            source_bundle_id = excluded.source_bundle_id,
            source_app_name = excluded.source_app_name,
            captured_at = excluded.captured_at
          """,
        arguments: [
          item.id, item.kind.rawValue, item.text, item.recognizedText, item.imageFilename, fileData,
          item.contentHash, item.sourceBundleIdentifier, item.sourceApplicationName,
          item.capturedAt.timeIntervalSince1970, item.isPinned,
        ]
      )
      let persistedID =
        try String.fetchOne(
          db,
          sql: "SELECT id FROM clipboard_items WHERE content_hash = ?",
          arguments: [item.contentHash]
        ) ?? item.id
      try db.execute(
        sql: "INSERT INTO clipboard_fts(item_id, text_content, recognized_text) VALUES (?, ?, ?)",
        arguments: [persistedID, item.text, item.recognizedText]
      )
    }
  }

  public func clipboardItems(query: String = "", limit: Int = 100) async throws
    -> [StoredClipboardItem]
  {
    try await database.read { db in
      let rows: [Row]
      let normalized = query.trimmingCharacters(in: .whitespacesAndNewlines)
      if normalized.isEmpty {
        rows = try Row.fetchAll(
          db,
          sql: """
            SELECT * FROM clipboard_items
            ORDER BY is_pinned DESC, captured_at DESC LIMIT ?
            """,
          arguments: [limit]
        )
      } else {
        let ftsQuery = normalized.split(whereSeparator: \.isWhitespace).map { "\($0)*" }
          .joined(separator: " ")
        rows = try Row.fetchAll(
          db,
          sql: """
            SELECT clipboard_items.* FROM clipboard_items
            JOIN clipboard_fts ON clipboard_fts.item_id = clipboard_items.id
            WHERE clipboard_fts MATCH ?
            ORDER BY is_pinned DESC, captured_at DESC LIMIT ?
            """,
          arguments: [ftsQuery, limit]
        )
      }
      return try rows.map(Self.decodeClipboardItem)
    }
  }

  public func clipboardItem(id: String) async throws -> StoredClipboardItem? {
    try await database.read { db in
      guard
        let row = try Row.fetchOne(
          db,
          sql: "SELECT * FROM clipboard_items WHERE id = ?",
          arguments: [id]
        )
      else { return nil }
      return try Self.decodeClipboardItem(row)
    }
  }

  public func setClipboardPinned(id: String, pinned: Bool) async throws {
    try await database.write { db in
      try db.execute(
        sql: "UPDATE clipboard_items SET is_pinned = ? WHERE id = ?",
        arguments: [pinned, id]
      )
    }
  }

  public func deleteClipboardItem(id: String) async throws -> String? {
    try await database.write { db in
      let filename = try String.fetchOne(
        db,
        sql: "SELECT image_filename FROM clipboard_items WHERE id = ?",
        arguments: [id]
      )
      try db.execute(sql: "DELETE FROM clipboard_fts WHERE item_id = ?", arguments: [id])
      try db.execute(sql: "DELETE FROM clipboard_items WHERE id = ?", arguments: [id])
      return filename
    }
  }

  public func deleteClipboardItems(sourceBundleIdentifier: String) async throws -> [String] {
    try await database.write { db in
      let rows = try Row.fetchAll(
        db,
        sql: "SELECT id, image_filename FROM clipboard_items WHERE source_bundle_id = ?",
        arguments: [sourceBundleIdentifier]
      )
      for row in rows {
        let id: String = row["id"]
        try db.execute(sql: "DELETE FROM clipboard_fts WHERE item_id = ?", arguments: [id])
      }
      try db.execute(
        sql: "DELETE FROM clipboard_items WHERE source_bundle_id = ?",
        arguments: [sourceBundleIdentifier]
      )
      return rows.compactMap { $0["image_filename"] as String? }
    }
  }

  public func purgeClipboardItems(olderThan date: Date) async throws -> [String] {
    try await database.write { db in
      let rows = try Row.fetchAll(
        db,
        sql: """
          SELECT id, image_filename FROM clipboard_items
          WHERE is_pinned = 0 AND captured_at < ?
          """,
        arguments: [date.timeIntervalSince1970]
      )
      for row in rows {
        let id: String = row["id"]
        try db.execute(sql: "DELETE FROM clipboard_fts WHERE item_id = ?", arguments: [id])
      }
      try db.execute(
        sql: "DELETE FROM clipboard_items WHERE is_pinned = 0 AND captured_at < ?",
        arguments: [date.timeIntervalSince1970]
      )
      return rows.compactMap { $0["image_filename"] as String? }
    }
  }

  public func recordEmojiUse(_ emoji: String, at date: Date = Date()) async throws {
    try await database.write { db in
      try db.execute(
        sql: """
          INSERT INTO emoji_recents(emoji, use_count, last_used_at) VALUES (?, 1, ?)
          ON CONFLICT(emoji) DO UPDATE SET
            use_count = use_count + 1, last_used_at = excluded.last_used_at
          """,
        arguments: [emoji, date.timeIntervalSince1970]
      )
    }
  }

  public func emojiRecents(limit: Int = 30) async throws -> [String] {
    try await database.read { db in
      try String.fetchAll(
        db,
        sql: "SELECT emoji FROM emoji_recents ORDER BY last_used_at DESC LIMIT ?",
        arguments: [limit]
      )
    }
  }

  public func recordColor(_ hex: String, at date: Date = Date()) async throws {
    try await database.write { db in
      try db.execute(
        sql: """
          INSERT INTO color_history(hex, last_used_at) VALUES (?, ?)
          ON CONFLICT(hex) DO UPDATE SET last_used_at = excluded.last_used_at
          """,
        arguments: [hex, date.timeIntervalSince1970]
      )
    }
  }

  public func colorHistory(limit: Int = 30) async throws -> [String] {
    try await database.read { db in
      try String.fetchAll(
        db,
        sql: "SELECT hex FROM color_history ORDER BY last_used_at DESC LIMIT ?",
        arguments: [limit]
      )
    }
  }

  public func snippets(query: String = "") async throws -> [Snippet] {
    try await database.read { db in
      let pattern = "%\(query)%"
      let rows = try Row.fetchAll(
        db,
        sql: query.isEmpty
          ? "SELECT * FROM snippets ORDER BY name"
          : """
          SELECT * FROM snippets
          WHERE name LIKE ? OR keyword LIKE ? OR body LIKE ? ORDER BY name
          """,
        arguments: query.isEmpty ? [] : [pattern, pattern, pattern]
      )
      return rows.map(Self.decodeSnippet)
    }
  }

  public func saveSnippet(_ snippet: Snippet) async throws {
    do {
      try await database.write { db in
        try db.execute(
          sql: """
            INSERT INTO snippets(
              id, folder_id, name, keyword, body, is_enabled, created_at, updated_at
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?)
            ON CONFLICT(id) DO UPDATE SET
              folder_id = excluded.folder_id,
              name = excluded.name,
              keyword = excluded.keyword,
              body = excluded.body,
              is_enabled = excluded.is_enabled,
              updated_at = excluded.updated_at
            """,
          arguments: [
            snippet.id, snippet.folderID, snippet.name, snippet.keyword, snippet.body,
            snippet.isEnabled, snippet.createdAt.timeIntervalSince1970,
            snippet.updatedAt.timeIntervalSince1970,
          ]
        )
      }
    } catch {
      throw HankStoreError.duplicateSnippetKeyword(snippet.keyword)
    }
  }

  public func deleteSnippet(id: String) async throws {
    try await database.write { db in
      try db.execute(sql: "DELETE FROM snippets WHERE id = ?", arguments: [id])
    }
  }

  public func windowLayouts() async throws -> [WindowLayout] {
    try await database.read { db in
      let layoutRows = try Row.fetchAll(
        db,
        sql: "SELECT * FROM window_layouts ORDER BY name COLLATE NOCASE"
      )
      return try layoutRows.map { layoutRow in
        let layoutID: String = layoutRow["id"]
        let slotRows = try Row.fetchAll(
          db,
          sql: "SELECT * FROM window_layout_slots WHERE layout_id = ? ORDER BY sort_order, id",
          arguments: [layoutID]
        )
        let slots = slotRows.map { row in
          WindowLayoutSlot(
            id: row["id"],
            bundleIdentifier: row["bundle_id"],
            titlePattern: row["title_pattern"],
            frame: NormalizedWindowFrame(
              x: row["x"],
              y: row["y"],
              width: row["width"],
              height: row["height"]
            ),
            displayIdentifier: row["display_uuid"],
            sortOrder: row["sort_order"]
          )
        }
        return WindowLayout(
          id: layoutID,
          name: layoutRow["name"],
          isMultiWindow: layoutRow["is_multi"],
          slots: slots,
          createdAt: Date(timeIntervalSince1970: layoutRow["created_at"]),
          updatedAt: Date(timeIntervalSince1970: layoutRow["updated_at"])
        )
      }
    }
  }

  public func saveWindowLayout(_ layout: WindowLayout) async throws {
    let name = layout.name.trimmingCharacters(in: .whitespacesAndNewlines)
    let normalizedName = SearchNormalization.normalize(name)
    guard !name.isEmpty, !normalizedName.isEmpty else {
      throw HankStoreError.duplicateWindowLayoutName(name)
    }
    do {
      try await database.write { db in
        try db.execute(
          sql: """
            INSERT INTO window_layouts(id, name, name_norm, is_multi, created_at, updated_at)
            VALUES (?, ?, ?, ?, ?, ?)
            ON CONFLICT(id) DO UPDATE SET
              name = excluded.name,
              name_norm = excluded.name_norm,
              is_multi = excluded.is_multi,
              updated_at = excluded.updated_at
            """,
          arguments: [
            layout.id, name, normalizedName, layout.isMultiWindow,
            layout.createdAt.timeIntervalSince1970, layout.updatedAt.timeIntervalSince1970,
          ]
        )
        try db.execute(
          sql: "DELETE FROM window_layout_slots WHERE layout_id = ?",
          arguments: [layout.id]
        )
        for (index, slot) in layout.slots.enumerated() {
          try db.execute(
            sql: """
              INSERT INTO window_layout_slots(
                id, layout_id, sort_order, bundle_id, title_pattern,
                x, y, width, height, display_uuid
              ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
              """,
            arguments: [
              slot.id, layout.id, index, slot.bundleIdentifier, slot.titlePattern,
              slot.frame.x, slot.frame.y, slot.frame.width, slot.frame.height,
              slot.displayIdentifier,
            ]
          )
        }
      }
    } catch {
      if String(describing: error).localizedCaseInsensitiveContains("name_norm") {
        throw HankStoreError.duplicateWindowLayoutName(name)
      }
      throw error
    }
  }

  public func deleteWindowLayout(id: String) async throws {
    try await database.write { db in
      try db.execute(sql: "DELETE FROM window_layouts WHERE id = ?", arguments: [id])
      try db.execute(
        sql: "DELETE FROM command_customizations WHERE command_id = ?",
        arguments: ["layout.\(id)"]
      )
    }
  }

  public func snippetExclusions(snippetID: String) async throws -> Set<String> {
    try await database.read { db in
      Set(
        try String.fetchAll(
          db,
          sql: "SELECT bundle_id FROM snippet_app_exclusions WHERE snippet_id = ?",
          arguments: [snippetID]
        ))
    }
  }

  public func setSnippetExclusion(
    snippetID: String,
    bundleIdentifier: String,
    excluded: Bool
  ) async throws {
    try await database.write { db in
      if excluded {
        try db.execute(
          sql: "INSERT OR IGNORE INTO snippet_app_exclusions(snippet_id, bundle_id) VALUES (?, ?)",
          arguments: [snippetID, bundleIdentifier]
        )
      } else {
        try db.execute(
          sql: "DELETE FROM snippet_app_exclusions WHERE snippet_id = ? AND bundle_id = ?",
          arguments: [snippetID, bundleIdentifier]
        )
      }
    }
  }

  private nonisolated static func decodeClipboardItem(_ row: Row) throws -> StoredClipboardItem {
    let data: Data? = row["file_urls_json"]
    let urls = try data.map { try JSONDecoder().decode([URL].self, from: $0) } ?? []
    return StoredClipboardItem(
      id: row["id"],
      kind: ClipboardContentKind(rawValue: row["content_kind"]) ?? .text,
      text: row["text_content"],
      recognizedText: row["recognized_text"],
      imageFilename: row["image_filename"],
      fileURLs: urls,
      contentHash: row["content_hash"],
      sourceBundleIdentifier: row["source_bundle_id"],
      sourceApplicationName: row["source_app_name"],
      capturedAt: Date(timeIntervalSince1970: row["captured_at"]),
      isPinned: row["is_pinned"]
    )
  }

  private nonisolated static func decodeSnippet(_ row: Row) -> Snippet {
    Snippet(
      id: row["id"],
      folderID: row["folder_id"],
      name: row["name"],
      keyword: row["keyword"],
      body: row["body"],
      isEnabled: row["is_enabled"],
      createdAt: Date(timeIntervalSince1970: row["created_at"]),
      updatedAt: Date(timeIntervalSince1970: row["updated_at"])
    )
  }
}
