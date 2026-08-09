import Foundation

struct RedactedDiagnosticsSnapshot: Codable, Sendable {
  let generatedAt: Date
  let hankVersion: String
  let hankBuild: String
  let macOSVersion: String
  let hardwareArchitecture: String
  let indexedApplicationCount: Int
  let lastHotKeyToFrameMilliseconds: Double?
  let lastLocalQueryMilliseconds: Double?
  let menuBarEnabled: Bool
  let launcherHotKeyAvailable: Bool
  let clipboardCaptureEnabled: Bool
  let snippetExpansionEnabled: Bool
  let fileSearchWholeDiskEnabled: Bool
  let storageLocations: [String]
  let privacyNotice: String
}
/// A deliberately narrow local logger. Callers can record lifecycle and performance
/// events, but this type has no API that accepts prompts, clipboard bodies, selected
/// text, attachments, or credentials.
actor DiagnosticCenter {
  private let directory: URL
  private let fileManager: FileManager
  private let encoder: JSONEncoder
  private let maximumLogBytes = 1_000_000
  private let retainedLogCount = 5

  init(directory: URL, fileManager: FileManager = .default) {
    self.directory = directory
    self.fileManager = fileManager
    encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
  }

  func record(category: String, event: String) {
    do {
      try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
      try rotateIfNeeded()
      let timestamp = ISO8601DateFormatter().string(from: Date())
      let line = "\(timestamp) [\(sanitize(category))] \(sanitize(event))\n"
      let data = Data(line.utf8)
      let url = directory.appending(path: "Hank.log")
      if !fileManager.fileExists(atPath: url.path) {
        try data.write(to: url, options: .atomic)
      } else {
        let handle = try FileHandle(forWritingTo: url)
        try handle.seekToEnd()
        try handle.write(contentsOf: data)
        try handle.close()
      }
    } catch {
      // Diagnostics must never make the application fail or interrupt the user.
    }
  }

  func export(_ snapshot: RedactedDiagnosticsSnapshot, to url: URL) throws {
    try encoder.encode(snapshot).write(to: url, options: .atomic)
  }

  private func rotateIfNeeded() throws {
    let current = directory.appending(path: "Hank.log")
    let size = (try? current.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
    guard size >= maximumLogBytes else { return }
    let oldest = directory.appending(path: "Hank.\(retainedLogCount).log")
    try? fileManager.removeItem(at: oldest)
    if retainedLogCount > 1 {
      for index in stride(from: retainedLogCount - 1, through: 1, by: -1) {
        let source = directory.appending(path: "Hank.\(index).log")
        let destination = directory.appending(path: "Hank.\(index + 1).log")
        if fileManager.fileExists(atPath: source.path) {
          try? fileManager.moveItem(at: source, to: destination)
        }
      }
    }
    try fileManager.moveItem(at: current, to: directory.appending(path: "Hank.1.log"))
  }

  private func sanitize(_ value: String) -> String {
    value
      .replacingOccurrences(of: "\n", with: " ")
      .replacingOccurrences(of: "\r", with: " ")
      .prefix(240)
      .description
  }
}
