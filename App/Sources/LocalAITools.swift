@preconcurrency import AppKit
import Foundation
@preconcurrency import EventKit
import HankAI
import HankBuiltins
import HankSecrets
import HankStore

struct FileSearchAIToolHandler: AIToolHandler {
  let descriptor = AIToolDescriptor(
    id: "search_files",
    name: "search_files",
    description: "Search file names on the locations Hank is allowed to index.",
    inputSchema: .object([
      "type": .string("object"),
      "properties": .object([
        "query": .object([
          "type": .string("string"),
          "description": .string("A file name or phrase to search for"),
        ])
      ]),
      "required": .array([.string("query")]),
      "additionalProperties": .bool(false),
    ]),
    exposesLocalData: true
  )

  let backend: SpotlightFileSearchBackend
  let wholeDisk: @Sendable () async -> Bool

  func execute(arguments: JSONValue) async throws -> AIToolExecutionResult {
    guard let query = arguments.objectValue?["query"]?.stringValue,
      !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    else { throw AIProviderError.invalidConfiguration("search_files needs a query.") }
    let results = try await backend.search(
      query: query,
      wholeDisk: await wholeDisk(),
      limit: 20
    )
    let text = results.isEmpty
      ? "No matching files."
      : results.map { "\($0.displayName) — \($0.url.path)" }.joined(separator: "\n")
    return AIToolExecutionResult(text: text)
  }
}

struct ReadFileAIToolHandler: AIToolHandler {
  let descriptor = AIToolDescriptor(
    id: "read_file",
    name: "read_file",
    description: "Read one explicitly approved local UTF-8 text file, up to 256 KB.",
    inputSchema: .object([
      "type": .string("object"),
      "properties": .object([
        "path": .object([
          "type": .string("string"),
          "description": .string("The absolute path of the file to read"),
        ])
      ]),
      "required": .array([.string("path")]),
      "additionalProperties": .bool(false),
    ]),
    exposesLocalData: true
  )

  func execute(arguments: JSONValue) async throws -> AIToolExecutionResult {
    guard let path = arguments.objectValue?["path"]?.stringValue, path.hasPrefix("/") else {
      throw AIProviderError.invalidConfiguration("read_file needs an absolute path.")
    }
    let url = URL(fileURLWithPath: path).standardizedFileURL.resolvingSymlinksInPath()
    let values = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
    guard values.isRegularFile == true else {
      throw AIProviderError.invalidConfiguration("The approved path is not a regular file.")
    }
    guard (values.fileSize ?? 0) <= 256 * 1_024 else {
      throw AIProviderError.invalidConfiguration("The file exceeds the 256 KB tool limit.")
    }
    let data = try Data(contentsOf: url, options: .mappedIfSafe)
    guard let text = String(data: data, encoding: .utf8) else {
      throw AIProviderError.invalidConfiguration("The file is not UTF-8 text.")
    }
    return AIToolExecutionResult(text: text)
  }
}

struct ClipboardSearchAIToolHandler: AIToolHandler {
  let descriptor = AIToolDescriptor(
    id: "search_clipboard",
    name: "search_clipboard",
    description: "Search Hank's opt-in local clipboard history for text.",
    inputSchema: .object([
      "type": .string("object"),
      "properties": .object([
        "query": .object([
          "type": .string("string"),
          "description": .string("Words to search for in clipboard history"),
        ])
      ]),
      "required": .array([.string("query")]),
      "additionalProperties": .bool(false),
    ]),
    exposesLocalData: true
  )

  let repository: GRDBUsageRepository

  func execute(arguments: JSONValue) async throws -> AIToolExecutionResult {
    guard let query = arguments.objectValue?["query"]?.stringValue else {
      throw AIProviderError.invalidConfiguration("search_clipboard needs a query.")
    }
    let items = try await repository.clipboardItems(query: query, limit: 10)
    let text = items.compactMap(\.text).joined(separator: "\n\n---\n\n")
    return AIToolExecutionResult(text: text.isEmpty ? "No matching clipboard text." : text)
  }
}

@MainActor
final class AIAlertToolAuthorizer: AIToolAuthorizer {
  func approve(call: AIToolCall, descriptor: AIToolDescriptor) async -> Bool {
    let alert = NSAlert()
    alert.alertStyle = descriptor.mutatesState ? .warning : .informational
    alert.messageText = "Allow AI Tool “\(descriptor.name)”?"
    let arguments = String(describing: call.arguments.foundationValue)
    alert.informativeText = "\(descriptor.description)\n\nRequested arguments:\n\(arguments)\n\nHank will allow this call once only."
    alert.addButton(withTitle: "Allow Once")
    alert.addButton(withTitle: "Deny")
    return alert.runModal() == .alertFirstButtonReturn
  }
}

struct CalendarLookupAIToolHandler: AIToolHandler {
  let descriptor = AIToolDescriptor(
    id: "calendar_lookup",
    name: "calendar_lookup",
    description: "Read calendar events in an explicitly requested date range.",
    inputSchema: .object([
      "type": .string("object"),
      "properties": .object([
        "start": .object(["type": .string("string"), "description": .string("ISO-8601 start date")]),
        "end": .object(["type": .string("string"), "description": .string("ISO-8601 end date")]),
      ]),
      "required": .array([.string("start"), .string("end")]),
      "additionalProperties": .bool(false),
    ]),
    exposesLocalData: true
  )

  func execute(arguments: JSONValue) async throws -> AIToolExecutionResult {
    guard let startRaw = arguments.objectValue?["start"]?.stringValue,
      let endRaw = arguments.objectValue?["end"]?.stringValue,
      let start = ISO8601DateFormatter().date(from: startRaw),
      let end = ISO8601DateFormatter().date(from: endRaw),
      end > start,
      end.timeIntervalSince(start) <= 366 * 86_400
    else { throw AIProviderError.invalidConfiguration("calendar_lookup needs a valid range no longer than one year.") }
    let store = EKEventStore()
    guard try await store.requestFullAccessToEvents() else {
      throw AIProviderError.unavailable("Calendar access was not granted.")
    }
    let events = store.events(matching: store.predicateForEvents(withStart: start, end: end, calendars: nil))
    let formatter = DateFormatter()
    formatter.dateStyle = .medium
    formatter.timeStyle = .short
    let text = events.prefix(100).map {
      "\($0.title ?? "Untitled") — \(formatter.string(from: $0.startDate)) to \(formatter.string(from: $0.endDate))"
    }.joined(separator: "\n")
    return AIToolExecutionResult(text: text.isEmpty ? "No events in that range." : text)
  }
}

struct CreateReminderAIToolHandler: AIToolHandler {
  let descriptor = AIToolDescriptor(
    id: "create_reminder",
    name: "create_reminder",
    description: "Create one reminder after showing its exact title and due date for confirmation.",
    inputSchema: .object([
      "type": .string("object"),
      "properties": .object([
        "title": .object(["type": .string("string")]),
        "due": .object(["type": .string("string"), "description": .string("Optional ISO-8601 due date")]),
      ]),
      "required": .array([.string("title")]),
      "additionalProperties": .bool(false),
    ]),
    mutatesState: true
  )

  func execute(arguments: JSONValue) async throws -> AIToolExecutionResult {
    guard let title = arguments.objectValue?["title"]?.stringValue?
      .trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty
    else { throw AIProviderError.invalidConfiguration("create_reminder needs a title.") }
    let dueRaw = arguments.objectValue?["due"]?.stringValue
    let due = dueRaw.flatMap { ISO8601DateFormatter().date(from: $0) }
    if dueRaw != nil && due == nil {
      throw AIProviderError.invalidConfiguration("The reminder due date must be ISO-8601.")
    }
    let store = EKEventStore()
    guard try await store.requestFullAccessToReminders() else {
      throw AIProviderError.unavailable("Reminders access was not granted.")
    }
    let reminder = EKReminder(eventStore: store)
    reminder.title = title
    reminder.calendar = store.defaultCalendarForNewReminders()
    if let due {
      reminder.dueDateComponents = Calendar.current.dateComponents(
        [.year, .month, .day, .hour, .minute], from: due)
    }
    try store.save(reminder, commit: true)
    return AIToolExecutionResult(text: "Created reminder: \(title)")
  }
}

struct WebSearchAIToolHandler: AIToolHandler {
  enum Provider: String, Sendable { case brave, tavily }

  let provider: Provider
  let vault: any CredentialVault
  var descriptor: AIToolDescriptor {
    AIToolDescriptor(
      id: "web_search_\(provider.rawValue)",
      name: "web_search_\(provider.rawValue)",
      description: "Search the public web through the user's \(provider.rawValue.capitalized) API key.",
      inputSchema: .object([
        "type": .string("object"),
        "properties": .object([
          "query": .object(["type": .string("string")])
        ]),
        "required": .array([.string("query")]),
        "additionalProperties": .bool(false),
      ])
    )
  }

  func execute(arguments: JSONValue) async throws -> AIToolExecutionResult {
    guard let query = arguments.objectValue?["query"]?.stringValue?
      .trimmingCharacters(in: .whitespacesAndNewlines), !query.isEmpty
    else { throw AIProviderError.invalidConfiguration("Web search needs a query.") }
    let secret: SecretID = provider == .brave ? "ai.web.brave.api-key" : "ai.web.tavily.api-key"
    guard let key = try await vault.value(for: secret), !key.isEmpty else {
      throw AIProviderError.unavailable(
        "Save a \(provider.rawValue.capitalized) search key in Hank Settings → AI first.")
    }
    switch provider {
    case .brave: return try await brave(query: query, key: key)
    case .tavily: return try await tavily(query: query, key: key)
    }
  }

  private func brave(query: String, key: String) async throws -> AIToolExecutionResult {
    var components = URLComponents(string: "https://api.search.brave.com/res/v1/web/search")!
    components.queryItems = [URLQueryItem(name: "q", value: query), URLQueryItem(name: "count", value: "8")]
    var request = URLRequest(url: components.url!)
    request.setValue(key, forHTTPHeaderField: "X-Subscription-Token")
    request.timeoutInterval = 15
    let (data, response) = try await URLSession.shared.data(for: request)
    try Self.requireSuccess(response, data: data)
    let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
    let web = json?["web"] as? [String: Any]
    let results = web?["results"] as? [[String: Any]] ?? []
    let text = results.map {
      "\($0["title"] as? String ?? "Untitled")\n\($0["url"] as? String ?? "")\n\($0["description"] as? String ?? "")"
    }.joined(separator: "\n\n")
    return AIToolExecutionResult(text: text.isEmpty ? "No web results." : text)
  }

  private func tavily(query: String, key: String) async throws -> AIToolExecutionResult {
    var request = URLRequest(url: URL(string: "https://api.tavily.com/search")!)
    request.httpMethod = "POST"
    request.timeoutInterval = 15
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    request.httpBody = try JSONSerialization.data(withJSONObject: [
      "api_key": key, "query": query, "max_results": 8, "search_depth": "basic",
    ])
    let (data, response) = try await URLSession.shared.data(for: request)
    try Self.requireSuccess(response, data: data)
    let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
    let results = json?["results"] as? [[String: Any]] ?? []
    let text = results.map {
      "\($0["title"] as? String ?? "Untitled")\n\($0["url"] as? String ?? "")\n\($0["content"] as? String ?? "")"
    }.joined(separator: "\n\n")
    return AIToolExecutionResult(text: text.isEmpty ? "No web results." : text)
  }

  private static func requireSuccess(_ response: URLResponse, data: Data) throws {
    guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
      let detail = String(data: data.prefix(512), encoding: .utf8) ?? "Unknown response"
      let status = (response as? HTTPURLResponse)?.statusCode ?? 0
      throw AIProviderError.transport("Search provider returned HTTP \(status): \(detail)")
    }
  }
}
