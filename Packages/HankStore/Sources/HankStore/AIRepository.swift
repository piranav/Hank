import Foundation
import GRDB
import HankAI
import HankKernel

public enum StoredAIMessageStatus: String, Hashable, Codable, Sendable {
  case streaming
  case completed
  case failed
  case cancelled
}

public struct StoredAIConversation: Identifiable, Hashable, Codable, Sendable {
  public let id: UUID
  public var title: String
  public var providerID: AIProviderID
  public var modelID: AIModelID
  public var systemPrompt: String?
  public let createdAt: Date
  public var updatedAt: Date

  public init(
    id: UUID = UUID(),
    title: String,
    providerID: AIProviderID,
    modelID: AIModelID,
    systemPrompt: String? = nil,
    createdAt: Date = Date(),
    updatedAt: Date = Date()
  ) {
    self.id = id
    self.title = title
    self.providerID = providerID
    self.modelID = modelID
    self.systemPrompt = systemPrompt
    self.createdAt = createdAt
    self.updatedAt = updatedAt
  }
}

public struct StoredAIMessage: Identifiable, Hashable, Codable, Sendable {
  public let id: UUID
  public let conversationID: UUID
  public let parentMessageID: UUID?
  public let branchID: UUID?
  public let branchParentMessageID: UUID?
  public let role: AIRole
  public var text: String
  public let providerID: AIProviderID?
  public let modelID: AIModelID?
  public var status: StoredAIMessageStatus
  public var usage: AIUsage
  public var errorSummary: String?
  public let createdAt: Date

  public init(
    id: UUID = UUID(),
    conversationID: UUID,
    parentMessageID: UUID? = nil,
    branchID: UUID? = nil,
    branchParentMessageID: UUID? = nil,
    role: AIRole,
    text: String,
    providerID: AIProviderID? = nil,
    modelID: AIModelID? = nil,
    status: StoredAIMessageStatus = .completed,
    usage: AIUsage = AIUsage(),
    errorSummary: String? = nil,
    createdAt: Date = Date()
  ) {
    self.id = id
    self.conversationID = conversationID
    self.parentMessageID = parentMessageID
    self.branchID = branchID
    self.branchParentMessageID = branchParentMessageID
    self.role = role
    self.text = text
    self.providerID = providerID
    self.modelID = modelID
    self.status = status
    self.usage = usage
    self.errorSummary = errorSummary
    self.createdAt = createdAt
  }
}

public enum StoredAIMessagePartKind: String, Hashable, Codable, Sendable {
  case text, file, image, document, summary
}

public struct StoredAIMessagePart: Identifiable, Hashable, Codable, Sendable {
  public let id: UUID
  public let messageID: UUID
  public let sortOrder: Int
  public let kind: StoredAIMessagePartKind
  public let text: String?
  public let displayName: String?
  public let localPath: String?
  public let mediaType: String?
  public let byteCount: Int
  public let isSensitiveSummary: Bool

  public init(
    id: UUID = UUID(), messageID: UUID, sortOrder: Int,
    kind: StoredAIMessagePartKind, text: String? = nil,
    displayName: String? = nil, localPath: String? = nil,
    mediaType: String? = nil, byteCount: Int = 0,
    isSensitiveSummary: Bool = false
  ) {
    self.id = id
    self.messageID = messageID
    self.sortOrder = sortOrder
    self.kind = kind
    self.text = text
    self.displayName = displayName
    self.localPath = localPath
    self.mediaType = mediaType
    self.byteCount = byteCount
    self.isSensitiveSummary = isSensitiveSummary
  }
}

public enum AIAttachmentKind: String, Hashable, Codable, Sendable {
  case file
  case image
  case document
  case selection
  case clipboard
  case browser
  case screen
  case command
}

public struct StoredAIAttachment: Identifiable, Hashable, Codable, Sendable {
  public let id: UUID
  public let messageID: UUID
  public let kind: AIAttachmentKind
  public let displayName: String
  public let sourceURL: URL?
  public let localPath: String?
  public let mediaType: String?
  public let byteCount: Int
  public let createdAt: Date

  public init(
    id: UUID = UUID(),
    messageID: UUID,
    kind: AIAttachmentKind,
    displayName: String,
    sourceURL: URL? = nil,
    localPath: String? = nil,
    mediaType: String? = nil,
    byteCount: Int = 0,
    createdAt: Date = Date()
  ) {
    self.id = id
    self.messageID = messageID
    self.kind = kind
    self.displayName = displayName
    self.sourceURL = sourceURL
    self.localPath = localPath
    self.mediaType = mediaType
    self.byteCount = byteCount
    self.createdAt = createdAt
  }
}

public enum AICommandOutputMode: String, CaseIterable, Hashable, Codable, Sendable {
  case show
  case copy
  case paste
  case replaceSelection
  case append
}

public struct StoredAICommand: Identifiable, Hashable, Codable, Sendable {
  public let id: UUID
  public var name: String
  public var prompt: String
  public var systemPrompt: String?
  public var providerID: AIProviderID?
  public var modelID: AIModelID?
  public var outputMode: AICommandOutputMode
  public var isEnabled: Bool
  public let createdAt: Date
  public var updatedAt: Date

  public init(
    id: UUID = UUID(),
    name: String,
    prompt: String,
    systemPrompt: String? = nil,
    providerID: AIProviderID? = nil,
    modelID: AIModelID? = nil,
    outputMode: AICommandOutputMode = .show,
    isEnabled: Bool = true,
    createdAt: Date = Date(),
    updatedAt: Date = Date()
  ) {
    self.id = id
    self.name = name
    self.prompt = prompt
    self.systemPrompt = systemPrompt
    self.providerID = providerID
    self.modelID = modelID
    self.outputMode = outputMode
    self.isEnabled = isEnabled
    self.createdAt = createdAt
    self.updatedAt = updatedAt
  }

  public var commandID: CommandID { CommandID(rawValue: "ai.command.\(id.uuidString.lowercased())") }
}

public struct StoredAIPreset: Identifiable, Hashable, Codable, Sendable {
  public let id: UUID
  public var name: String
  public var providerID: AIProviderID
  public var modelID: AIModelID
  public var systemPrompt: String?
  public var temperature: Double?
  public var toolIDs: [String]
  public var defaultContexts: [AIAttachmentKind]
  public let createdAt: Date
  public var updatedAt: Date

  public init(
    id: UUID = UUID(),
    name: String,
    providerID: AIProviderID,
    modelID: AIModelID,
    systemPrompt: String? = nil,
    temperature: Double? = nil,
    toolIDs: [String] = [],
    defaultContexts: [AIAttachmentKind] = [],
    createdAt: Date = Date(),
    updatedAt: Date = Date()
  ) {
    self.id = id
    self.name = name
    self.providerID = providerID
    self.modelID = modelID
    self.systemPrompt = systemPrompt
    self.temperature = temperature
    self.toolIDs = toolIDs
    self.defaultContexts = defaultContexts
    self.createdAt = createdAt
    self.updatedAt = updatedAt
  }
}

extension GRDBUsageRepository {
  public func ensureDefaultAIProviders(
    _ defaults: [AIProviderConfiguration] = AIProviderPresets.defaults
  ) async throws {
    for configuration in defaults {
      try await database.write { db in
        let headerData = try JSONEncoder().encode(configuration.secretHeaderNames)
        let nonSecretHeaderData = try JSONEncoder().encode(configuration.nonSecretHeaders)
        let proxyData = try configuration.proxy.map { try JSONEncoder().encode($0) }
        try db.execute(
          sql: """
            INSERT OR IGNORE INTO ai_providers(
              id, kind, display_name, base_url, is_enabled, default_model_id,
              organization_id, project_id, secret_header_names_json,
              request_timeout, allows_insecure_http, updated_at,
              api_style, proxy_metadata_json, non_secret_headers_json
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            """,
          arguments: [
            configuration.id.rawValue, configuration.kind.rawValue,
            configuration.displayName, configuration.baseURL.absoluteString,
            configuration.isEnabled, configuration.defaultModelID?.rawValue,
            configuration.organizationID, configuration.projectID, headerData,
            configuration.requestTimeoutSeconds, configuration.allowsInsecureHTTP,
            Date().timeIntervalSince1970, configuration.apiStyle.rawValue,
            proxyData, nonSecretHeaderData,
          ]
        )
        if let defaultModelID = configuration.defaultModelID {
          try db.execute(
            sql: "UPDATE ai_providers SET default_model_id = COALESCE(default_model_id, ?) WHERE id = ?",
            arguments: [defaultModelID.rawValue, configuration.id.rawValue]
          )
        }
      }
    }
  }

  public func aiProviderConfigurations() async throws -> [AIProviderConfiguration] {
    try await database.read { db in
      try Row.fetchAll(db, sql: "SELECT * FROM ai_providers ORDER BY display_name COLLATE NOCASE")
        .compactMap(Self.decodeAIProvider)
    }
  }

  public func saveAIProviderConfiguration(_ configuration: AIProviderConfiguration) async throws {
    let headerData = try JSONEncoder().encode(configuration.secretHeaderNames)
    let nonSecretHeaderData = try JSONEncoder().encode(configuration.nonSecretHeaders)
    let proxyData = try configuration.proxy.map { try JSONEncoder().encode($0) }
    try await database.write { db in
      try db.execute(
        sql: """
          INSERT INTO ai_providers(
            id, kind, display_name, base_url, is_enabled, default_model_id,
            organization_id, project_id, secret_header_names_json,
            request_timeout, allows_insecure_http, updated_at,
            api_style, proxy_metadata_json, non_secret_headers_json
          ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
          ON CONFLICT(id) DO UPDATE SET
            kind = excluded.kind,
            display_name = excluded.display_name,
            base_url = excluded.base_url,
            is_enabled = excluded.is_enabled,
            default_model_id = excluded.default_model_id,
            organization_id = excluded.organization_id,
            project_id = excluded.project_id,
            secret_header_names_json = excluded.secret_header_names_json,
            request_timeout = excluded.request_timeout,
            allows_insecure_http = excluded.allows_insecure_http,
            api_style = excluded.api_style,
            proxy_metadata_json = excluded.proxy_metadata_json,
            non_secret_headers_json = excluded.non_secret_headers_json,
            updated_at = excluded.updated_at
          """,
        arguments: [
          configuration.id.rawValue, configuration.kind.rawValue,
          configuration.displayName, configuration.baseURL.absoluteString,
          configuration.isEnabled, configuration.defaultModelID?.rawValue,
          configuration.organizationID, configuration.projectID, headerData,
          configuration.requestTimeoutSeconds, configuration.allowsInsecureHTTP,
          Date().timeIntervalSince1970, configuration.apiStyle.rawValue,
          proxyData, nonSecretHeaderData,
        ]
      )
    }
  }

  public func deleteAIProviderConfiguration(id: AIProviderID) async throws {
    try await database.write { db in
      try db.execute(sql: "DELETE FROM ai_providers WHERE id = ?", arguments: [id.rawValue])
    }
  }

  public func saveAIModels(
    _ models: [AIModelDescriptor],
    providerID: AIProviderID,
    fetchedAt: Date = Date()
  ) async throws {
    try await database.write { db in
      try db.execute(sql: "DELETE FROM ai_model_cache WHERE provider_id = ?", arguments: [providerID.rawValue])
      for model in models {
        try db.execute(
          sql: "INSERT INTO ai_model_cache(provider_id, model_id, descriptor_json, fetched_at) VALUES (?, ?, ?, ?)",
          arguments: [
            providerID.rawValue, model.id.rawValue, try JSONEncoder().encode(model),
            fetchedAt.timeIntervalSince1970,
          ]
        )
      }
    }
  }

  public func cachedAIModels(providerID: AIProviderID) async throws -> [AIModelDescriptor] {
    try await database.read { db in
      try Row.fetchAll(
        db,
        sql: "SELECT descriptor_json FROM ai_model_cache WHERE provider_id = ? ORDER BY model_id",
        arguments: [providerID.rawValue]
      ).compactMap { row in
        let data: Data = row["descriptor_json"]
        return try? JSONDecoder().decode(AIModelDescriptor.self, from: data)
      }
    }
  }

  public func saveAIConversation(_ conversation: StoredAIConversation) async throws {
    try await database.write { db in
      try db.execute(
        sql: """
          INSERT INTO ai_conversations(id, title, provider_id, model_id, system_prompt, created_at, updated_at)
          VALUES (?, ?, ?, ?, ?, ?, ?)
          ON CONFLICT(id) DO UPDATE SET title = excluded.title,
            provider_id = excluded.provider_id, model_id = excluded.model_id,
            system_prompt = excluded.system_prompt, updated_at = excluded.updated_at
          """,
        arguments: [
          conversation.id.uuidString, conversation.title, conversation.providerID.rawValue,
          conversation.modelID.rawValue, conversation.systemPrompt,
          conversation.createdAt.timeIntervalSince1970, conversation.updatedAt.timeIntervalSince1970,
        ]
      )
    }
  }

  public func aiConversations(query: String = "", limit: Int = 100) async throws
    -> [StoredAIConversation]
  {
    try await database.read { db in
      let rows: [Row]
      if query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
        rows = try Row.fetchAll(
          db,
          sql: "SELECT * FROM ai_conversations ORDER BY updated_at DESC LIMIT ?",
          arguments: [limit]
        )
      } else {
        let ftsQuery = query.split(whereSeparator: { $0.isWhitespace }).map { "\($0)*" }
          .joined(separator: " ")
        rows = try Row.fetchAll(
          db,
          sql: """
            SELECT ai_conversations.* FROM ai_conversations
            WHERE ai_conversations.title LIKE ? OR ai_conversations.id IN (
              SELECT conversation_id FROM ai_message_fts WHERE ai_message_fts MATCH ?
            )
            ORDER BY ai_conversations.updated_at DESC LIMIT ?
            """,
          arguments: ["%\(query)%", ftsQuery, limit]
        )
      }
      return rows.compactMap(Self.decodeAIConversation)
    }
  }

  public func deleteAIConversation(id: UUID) async throws {
    try await database.write { db in
      try db.execute(
        sql: "DELETE FROM ai_message_fts WHERE conversation_id = ?", arguments: [id.uuidString])
      try db.execute(sql: "DELETE FROM ai_conversations WHERE id = ?", arguments: [id.uuidString])
    }
  }

  public func saveAIMessage(_ message: StoredAIMessage) async throws {
    try await database.write { db in
      try db.execute(
        sql: """
          INSERT INTO ai_messages(
            id, conversation_id, parent_message_id, role, text_content, provider_id,
            model_id, status, input_tokens, output_tokens, cached_input_tokens,
            error_summary, created_at, branch_id, branch_parent_message_id
          ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
          ON CONFLICT(id) DO UPDATE SET text_content = excluded.text_content,
            status = excluded.status, input_tokens = excluded.input_tokens,
            output_tokens = excluded.output_tokens, cached_input_tokens = excluded.cached_input_tokens,
            error_summary = excluded.error_summary
          """,
        arguments: [
          message.id.uuidString, message.conversationID.uuidString,
          message.parentMessageID?.uuidString, message.role.rawValue, message.text,
          message.providerID?.rawValue, message.modelID?.rawValue, message.status.rawValue,
          message.usage.inputTokens, message.usage.outputTokens, message.usage.cachedInputTokens,
          message.errorSummary, message.createdAt.timeIntervalSince1970,
          message.branchID?.uuidString, message.branchParentMessageID?.uuidString,
        ]
      )
      try db.execute(sql: "DELETE FROM ai_message_fts WHERE message_id = ?", arguments: [message.id.uuidString])
      try db.execute(
        sql: "INSERT INTO ai_message_fts(message_id, conversation_id, text_content) VALUES (?, ?, ?)",
        arguments: [message.id.uuidString, message.conversationID.uuidString, message.text]
      )
      try db.execute(
        sql: "UPDATE ai_conversations SET updated_at = ? WHERE id = ?",
        arguments: [Date().timeIntervalSince1970, message.conversationID.uuidString]
      )
    }
  }

  public func aiMessages(conversationID: UUID) async throws -> [StoredAIMessage] {
    try await database.read { db in
      try Row.fetchAll(
        db,
        sql: "SELECT * FROM ai_messages WHERE conversation_id = ? ORDER BY created_at, rowid",
        arguments: [conversationID.uuidString]
      ).compactMap(Self.decodeAIMessage)
    }
  }

  public func deleteAIMessage(id: UUID) async throws {
    try await database.write { db in
      try db.execute(sql: "DELETE FROM ai_message_fts WHERE message_id = ?", arguments: [id.uuidString])
      try db.execute(sql: "DELETE FROM ai_messages WHERE id = ?", arguments: [id.uuidString])
    }
  }

  public func saveAIMessageParts(_ parts: [StoredAIMessagePart], messageID: UUID) async throws {
    try await database.write { db in
      try db.execute(sql: "DELETE FROM ai_message_parts WHERE message_id = ?", arguments: [messageID.uuidString])
      for part in parts.sorted(by: { $0.sortOrder < $1.sortOrder }) {
        try db.execute(
          sql: """
            INSERT INTO ai_message_parts(
              id, message_id, sort_order, kind, text_content, display_name,
              local_path, media_type, byte_count, is_sensitive_summary
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            """,
          arguments: [
            part.id.uuidString, messageID.uuidString, part.sortOrder, part.kind.rawValue,
            part.text, part.displayName, part.localPath, part.mediaType,
            part.byteCount, part.isSensitiveSummary,
          ]
        )
      }
    }
  }

  public func aiMessageParts(messageID: UUID) async throws -> [StoredAIMessagePart] {
    try await database.read { db in
      try Row.fetchAll(
        db, sql: "SELECT * FROM ai_message_parts WHERE message_id = ? ORDER BY sort_order",
        arguments: [messageID.uuidString]
      ).compactMap { row in
        guard let id = UUID(uuidString: row["id"]),
          let kind = StoredAIMessagePartKind(rawValue: row["kind"])
        else { return nil }
        return StoredAIMessagePart(
          id: id, messageID: messageID, sortOrder: row["sort_order"], kind: kind,
          text: row["text_content"], displayName: row["display_name"],
          localPath: row["local_path"], mediaType: row["media_type"],
          byteCount: row["byte_count"], isSensitiveSummary: row["is_sensitive_summary"]
        )
      }
    }
  }

  public func saveAIAttachment(_ attachment: StoredAIAttachment) async throws {
    try await database.write { db in
      try db.execute(
        sql: """
          INSERT INTO ai_attachments(
            id, message_id, kind, display_name, source_url, local_path,
            media_type, byte_count, created_at
          ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
          """,
        arguments: [
          attachment.id.uuidString, attachment.messageID.uuidString, attachment.kind.rawValue,
          attachment.displayName, attachment.sourceURL?.absoluteString, attachment.localPath,
          attachment.mediaType, attachment.byteCount, attachment.createdAt.timeIntervalSince1970,
        ]
      )
    }
  }

  public func aiAttachments(messageID: UUID) async throws -> [StoredAIAttachment] {
    try await database.read { db in
      try Row.fetchAll(
        db,
        sql: "SELECT * FROM ai_attachments WHERE message_id = ? ORDER BY created_at",
        arguments: [messageID.uuidString]
      ).compactMap(Self.decodeAIAttachment)
    }
  }

  public func aiCommands() async throws -> [StoredAICommand] {
    try await database.read { db in
      try Row.fetchAll(db, sql: "SELECT * FROM ai_commands ORDER BY name COLLATE NOCASE")
        .compactMap(Self.decodeAICommand)
    }
  }

  public func saveAICommand(_ command: StoredAICommand) async throws {
    let name = command.name.trimmingCharacters(in: .whitespacesAndNewlines)
    let normalized = SearchNormalization.normalize(name)
    guard !name.isEmpty, !normalized.isEmpty else {
      throw AIProviderError.invalidConfiguration("AI command names cannot be empty.")
    }
    try await database.write { db in
      try db.execute(
        sql: """
          INSERT INTO ai_commands(
            id, name, name_norm, prompt, system_prompt, provider_id, model_id,
            output_mode, is_enabled, created_at, updated_at
          ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
          ON CONFLICT(id) DO UPDATE SET name = excluded.name, name_norm = excluded.name_norm,
            prompt = excluded.prompt, system_prompt = excluded.system_prompt,
            provider_id = excluded.provider_id, model_id = excluded.model_id,
            output_mode = excluded.output_mode, is_enabled = excluded.is_enabled,
            updated_at = excluded.updated_at
          """,
        arguments: [
          command.id.uuidString, name, normalized, command.prompt, command.systemPrompt,
          command.providerID?.rawValue, command.modelID?.rawValue, command.outputMode.rawValue,
          command.isEnabled, command.createdAt.timeIntervalSince1970,
          command.updatedAt.timeIntervalSince1970,
        ]
      )
    }
  }

  public func deleteAICommand(id: UUID) async throws {
    let commandID = "ai.command.\(id.uuidString.lowercased())"
    try await database.write { db in
      try db.execute(sql: "DELETE FROM ai_commands WHERE id = ?", arguments: [id.uuidString])
      try db.execute(sql: "DELETE FROM command_customizations WHERE command_id = ?", arguments: [commandID])
    }
  }

  public func aiPresets() async throws -> [StoredAIPreset] {
    try await database.read { db in
      try Row.fetchAll(db, sql: "SELECT * FROM ai_presets ORDER BY name COLLATE NOCASE")
        .compactMap(Self.decodeAIPreset)
    }
  }

  public func saveAIPreset(_ preset: StoredAIPreset) async throws {
    let name = preset.name.trimmingCharacters(in: .whitespacesAndNewlines)
    let normalized = SearchNormalization.normalize(name)
    guard !name.isEmpty, !normalized.isEmpty else {
      throw AIProviderError.invalidConfiguration("AI preset names cannot be empty.")
    }
    let tools = try JSONEncoder().encode(preset.toolIDs)
    let contexts = try JSONEncoder().encode(preset.defaultContexts)
    try await database.write { db in
      try db.execute(
        sql: """
          INSERT INTO ai_presets(
            id, name, name_norm, provider_id, model_id, system_prompt, temperature,
            tools_json, default_context_json, created_at, updated_at
          ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
          ON CONFLICT(id) DO UPDATE SET name = excluded.name, name_norm = excluded.name_norm,
            provider_id = excluded.provider_id, model_id = excluded.model_id,
            system_prompt = excluded.system_prompt, temperature = excluded.temperature,
            tools_json = excluded.tools_json, default_context_json = excluded.default_context_json,
            updated_at = excluded.updated_at
          """,
        arguments: [
          preset.id.uuidString, name, normalized, preset.providerID.rawValue,
          preset.modelID.rawValue, preset.systemPrompt, preset.temperature, tools, contexts,
          preset.createdAt.timeIntervalSince1970, preset.updatedAt.timeIntervalSince1970,
        ]
      )
    }
  }

  public func deleteAIPreset(id: UUID) async throws {
    try await database.write { db in
      try db.execute(sql: "DELETE FROM ai_presets WHERE id = ?", arguments: [id.uuidString])
    }
  }

  private nonisolated static func decodeAIProvider(_ row: Row) -> AIProviderConfiguration? {
    guard let kind = AIProviderKind(rawValue: row["kind"]),
      let url = URL(string: row["base_url"] as String)
    else { return nil }
    let headerData: Data = row["secret_header_names_json"]
    let headers = (try? JSONDecoder().decode([String].self, from: headerData)) ?? []
    let nonSecretHeaderData: Data? = row["non_secret_headers_json"]
    let nonSecretHeaders = nonSecretHeaderData.flatMap {
      try? JSONDecoder().decode([String: String].self, from: $0)
    } ?? [:]
    let proxyData: Data? = row["proxy_metadata_json"]
    let proxy = proxyData.flatMap {
      try? JSONDecoder().decode(AIProxyConfiguration.self, from: $0)
    }
    let model: String? = row["default_model_id"]
    return AIProviderConfiguration(
      id: AIProviderID(rawValue: row["id"]), kind: kind,
      displayName: row["display_name"], baseURL: url, isEnabled: row["is_enabled"],
      defaultModelID: model.map(AIModelID.init(rawValue:)),
      organizationID: row["organization_id"], projectID: row["project_id"],
      secretHeaderNames: headers, requestTimeoutSeconds: row["request_timeout"],
      allowsInsecureHTTP: row["allows_insecure_http"],
      apiStyle: AIAPIStyle(rawValue: row["api_style"]) ?? .automatic,
      nonSecretHeaders: nonSecretHeaders,
      proxy: proxy
    )
  }

  private nonisolated static func decodeAIConversation(_ row: Row) -> StoredAIConversation? {
    guard let id = UUID(uuidString: row["id"]) else { return nil }
    return StoredAIConversation(
      id: id, title: row["title"], providerID: AIProviderID(rawValue: row["provider_id"]),
      modelID: AIModelID(rawValue: row["model_id"]), systemPrompt: row["system_prompt"],
      createdAt: Date(timeIntervalSince1970: row["created_at"]),
      updatedAt: Date(timeIntervalSince1970: row["updated_at"])
    )
  }

  private nonisolated static func decodeAIMessage(_ row: Row) -> StoredAIMessage? {
    guard let id = UUID(uuidString: row["id"]),
      let conversationID = UUID(uuidString: row["conversation_id"]),
      let role = AIRole(rawValue: row["role"]),
      let status = StoredAIMessageStatus(rawValue: row["status"])
    else { return nil }
    let parent: String? = row["parent_message_id"]
    let branch: String? = row["branch_id"]
    let branchParent: String? = row["branch_parent_message_id"]
    let provider: String? = row["provider_id"]
    let model: String? = row["model_id"]
    return StoredAIMessage(
      id: id, conversationID: conversationID, parentMessageID: parent.flatMap(UUID.init(uuidString:)),
      branchID: branch.flatMap(UUID.init(uuidString:)),
      branchParentMessageID: branchParent.flatMap(UUID.init(uuidString:)),
      role: role, text: row["text_content"],
      providerID: provider.map(AIProviderID.init(rawValue:)),
      modelID: model.map(AIModelID.init(rawValue:)), status: status,
      usage: AIUsage(
        inputTokens: row["input_tokens"], outputTokens: row["output_tokens"],
        cachedInputTokens: row["cached_input_tokens"]),
      errorSummary: row["error_summary"],
      createdAt: Date(timeIntervalSince1970: row["created_at"])
    )
  }

  private nonisolated static func decodeAIAttachment(_ row: Row) -> StoredAIAttachment? {
    guard let id = UUID(uuidString: row["id"]),
      let messageID = UUID(uuidString: row["message_id"]),
      let kind = AIAttachmentKind(rawValue: row["kind"])
    else { return nil }
    let source: String? = row["source_url"]
    return StoredAIAttachment(
      id: id, messageID: messageID, kind: kind, displayName: row["display_name"],
      sourceURL: source.flatMap(URL.init(string:)), localPath: row["local_path"],
      mediaType: row["media_type"], byteCount: row["byte_count"],
      createdAt: Date(timeIntervalSince1970: row["created_at"])
    )
  }

  private nonisolated static func decodeAICommand(_ row: Row) -> StoredAICommand? {
    guard let id = UUID(uuidString: row["id"]),
      let mode = AICommandOutputMode(rawValue: row["output_mode"])
    else { return nil }
    let provider: String? = row["provider_id"]
    let model: String? = row["model_id"]
    return StoredAICommand(
      id: id, name: row["name"], prompt: row["prompt"], systemPrompt: row["system_prompt"],
      providerID: provider.map(AIProviderID.init(rawValue:)),
      modelID: model.map(AIModelID.init(rawValue:)), outputMode: mode,
      isEnabled: row["is_enabled"], createdAt: Date(timeIntervalSince1970: row["created_at"]),
      updatedAt: Date(timeIntervalSince1970: row["updated_at"])
    )
  }

  private nonisolated static func decodeAIPreset(_ row: Row) -> StoredAIPreset? {
    guard let id = UUID(uuidString: row["id"]) else { return nil }
    let toolsData: Data = row["tools_json"]
    let contextsData: Data = row["default_context_json"]
    return StoredAIPreset(
      id: id, name: row["name"], providerID: AIProviderID(rawValue: row["provider_id"]),
      modelID: AIModelID(rawValue: row["model_id"]), systemPrompt: row["system_prompt"],
      temperature: row["temperature"],
      toolIDs: (try? JSONDecoder().decode([String].self, from: toolsData)) ?? [],
      defaultContexts: (try? JSONDecoder().decode([AIAttachmentKind].self, from: contextsData)) ?? [],
      createdAt: Date(timeIntervalSince1970: row["created_at"]),
      updatedAt: Date(timeIntervalSince1970: row["updated_at"])
    )
  }
}
