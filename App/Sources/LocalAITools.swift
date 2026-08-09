@preconcurrency import AppKit
import Foundation
import HankAI
import HankBuiltins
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
