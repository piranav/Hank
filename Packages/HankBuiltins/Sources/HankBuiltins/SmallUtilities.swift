import CryptoKit
import Foundation
import HankKernel
import Security

public enum SmallUtilityKind: String, CaseIterable, Codable, Sendable {
  case scratchpad, timer, alarm, weather, giphy, tenor
  case password, uuid, lorem, sha256, sha512, md5
  case base64Encode, base64Decode, jwtDecode, urlEncode, urlDecode
  case jsonFormat, jsonMinify, sqlFormat, qrGenerate, qrRead
  case dictionary, translation, typingPractice, confetti
  case systemOverview = "system-overview"

  public var commandID: CommandID { CommandID(rawValue: "builtin.\(rawValue)") }
}

public enum SmallUtilityActionID {
  public static let run: CommandActionID = "small.run"
}

public struct SmallUtilityProvider: CommandProvider {
  public let id: ProviderID = "small.utilities"
  public let scopes: Set<CommandScopeID> = []

  public init() {}

  public func rootCommands() async -> [CommandDescriptor] {
    Self.catalog.map { item in
      CommandDescriptor(
        id: item.kind.commandID,
        title: item.title,
        subtitle: item.subtitle,
        icon: .systemSymbol(item.icon),
        keywords: item.keywords,
        exposesTextualOutput: item.kind == .systemOverview,
        kind: .utility(UtilityMetadata(identifier: "small.\(item.kind.rawValue)")),
        actions: [
          CommandActionDescriptor(
            id: SmallUtilityActionID.run,
            title: item.actionTitle,
            shortcutHint: "↩"
          )
        ]
      )
    }
  }

  public func search(_ request: ProviderSearchRequest) -> AsyncThrowingStream<SearchBatch, Error> {
    AsyncThrowingStream { continuation in
      continuation.yield(
        SearchBatch(providerID: id, scope: request.scope, revision: request.revision, results: []))
      continuation.finish()
    }
  }

  private struct CatalogItem {
    let kind: SmallUtilityKind
    let title: String
    let subtitle: String
    let icon: String
    let actionTitle: String
    let keywords: [String]
  }

  private static let catalog: [CatalogItem] = [
    .init(kind: .scratchpad, title: "Open Scratchpad", subtitle: "One local Markdown note", icon: "note.text", actionTitle: "Open", keywords: ["markdown", "notes"]),
    .init(kind: .timer, title: "Start Timer", subtitle: "Persistent countdown with notification", icon: "timer", actionTitle: "Start", keywords: ["countdown", "remind"]),
    .init(kind: .alarm, title: "Create Alarm", subtitle: "Schedule a local notification", icon: "alarm", actionTitle: "Create", keywords: ["notification", "remind"]),
    .init(kind: .weather, title: "Check Weather", subtitle: "Explicit Open-Meteo lookup", icon: "cloud.sun", actionTitle: "Search", keywords: ["forecast", "temperature"]),
    .init(kind: .giphy, title: "Search Giphy", subtitle: "Uses your Giphy API key", icon: "photo.on.rectangle.angled", actionTitle: "Search", keywords: ["gif", "image"]),
    .init(kind: .tenor, title: "Search Tenor", subtitle: "Uses your Tenor API key", icon: "photo.stack", actionTitle: "Search", keywords: ["gif", "image"]),
    .init(kind: .password, title: "Generate Password", subtitle: "Cryptographically secure password", icon: "key.fill", actionTitle: "Generate", keywords: ["random", "secure"]),
    .init(kind: .uuid, title: "Generate UUID", subtitle: "Create a random UUID", icon: "number", actionTitle: "Generate", keywords: ["guid", "random"]),
    .init(kind: .lorem, title: "Generate Lorem Ipsum", subtitle: "Local placeholder text", icon: "text.alignleft", actionTitle: "Generate", keywords: ["dummy", "placeholder"]),
    .init(kind: .sha256, title: "SHA-256", subtitle: "Hash text locally", icon: "number.square", actionTitle: "Hash", keywords: ["digest", "checksum"]),
    .init(kind: .sha512, title: "SHA-512", subtitle: "Hash text locally", icon: "number.square.fill", actionTitle: "Hash", keywords: ["digest", "checksum"]),
    .init(kind: .md5, title: "MD5 (Legacy, Not Secure)", subtitle: "Compatibility hash only", icon: "exclamationmark.shield", actionTitle: "Hash", keywords: ["legacy", "digest"]),
    .init(kind: .base64Encode, title: "Base64 Encode", subtitle: "Encode UTF-8 text", icon: "chevron.left.forwardslash.chevron.right", actionTitle: "Encode", keywords: ["developer", "convert"]),
    .init(kind: .base64Decode, title: "Base64 Decode", subtitle: "Decode to UTF-8 text", icon: "chevron.right.forwardslash.chevron.left", actionTitle: "Decode", keywords: ["developer", "convert"]),
    .init(kind: .jwtDecode, title: "Decode JWT", subtitle: "Read claims without verifying the signature", icon: "doc.text.magnifyingglass", actionTitle: "Decode", keywords: ["token", "json", "unverified"]),
    .init(kind: .urlEncode, title: "URL Encode", subtitle: "Percent-encode text", icon: "link", actionTitle: "Encode", keywords: ["percent", "developer"]),
    .init(kind: .urlDecode, title: "URL Decode", subtitle: "Decode percent escapes", icon: "link.badge.plus", actionTitle: "Decode", keywords: ["percent", "developer"]),
    .init(kind: .jsonFormat, title: "Format JSON", subtitle: "Pretty-print JSON locally", icon: "curlybraces", actionTitle: "Format", keywords: ["pretty", "developer"]),
    .init(kind: .jsonMinify, title: "Minify JSON", subtitle: "Remove insignificant whitespace", icon: "arrow.down.right.and.arrow.up.left", actionTitle: "Minify", keywords: ["compact", "developer"]),
    .init(kind: .sqlFormat, title: "Format SQL", subtitle: "Readable local SQL formatting", icon: "cylinder", actionTitle: "Format", keywords: ["database", "query"]),
    .init(kind: .qrGenerate, title: "Generate QR Code", subtitle: "Save text or a URL as PNG", icon: "qrcode", actionTitle: "Generate", keywords: ["barcode", "png"]),
    .init(kind: .qrRead, title: "Read QR from Clipboard", subtitle: "Recognize a clipboard image with Vision", icon: "qrcode.viewfinder", actionTitle: "Read", keywords: ["scan", "vision"]),
    .init(kind: .dictionary, title: "Define a Word", subtitle: "Use the macOS system dictionary", icon: "character.book.closed", actionTitle: "Define", keywords: ["meaning", "dictionary"]),
    .init(kind: .translation, title: "Translate Text", subtitle: "Use Apple's on-device Translation framework", icon: "translate", actionTitle: "Translate", keywords: ["language", "local"]),
    .init(kind: .typingPractice, title: "Typing Practice", subtitle: "Measure WPM and accuracy locally", icon: "keyboard", actionTitle: "Practice", keywords: ["speed", "wpm"]),
    .init(kind: .confetti, title: "Celebrate with Confetti", subtitle: "Reduced-motion-aware overlay", icon: "party.popper.fill", actionTitle: "Celebrate", keywords: ["celebrate", "fun"]),
    .init(kind: .systemOverview, title: "System Overview", subtitle: "Copy safe local system facts", icon: "desktopcomputer", actionTitle: "Show", keywords: ["system", "uptime", "memory"]),
  ]
}

public enum SmallUtilityError: LocalizedError, Equatable, Sendable {
  case invalidBase64
  case invalidUTF8
  case invalidJWT
  case invalidJSON(String)
  case invalidURLPercentEncoding
  case randomGenerationFailed

  public var errorDescription: String? {
    switch self {
    case .invalidBase64: "That text is not valid Base64."
    case .invalidUTF8: "The decoded bytes are not UTF-8 text."
    case .invalidJWT: "A JWT must contain decodable header and payload segments. Signature verification is intentionally not performed."
    case .invalidJSON(let message): "Invalid JSON: \(message)"
    case .invalidURLPercentEncoding: "That text contains invalid percent escapes."
    case .randomGenerationFailed: "macOS could not generate secure random bytes."
    }
  }
}

public enum SmallUtilityTransforms {
  public static func password(length: Int = 24) throws -> String {
    let count = min(256, max(8, length))
    let alphabet = Array("ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz23456789!@#$%^&*-_=+")
    var bytes = [UInt8](repeating: 0, count: count)
    guard SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess else {
      throw SmallUtilityError.randomGenerationFailed
    }
    return String(bytes.map { alphabet[Int($0) % alphabet.count] })
  }

  public static func hash(_ text: String, kind: SmallUtilityKind) -> String {
    let data = Data(text.utf8)
    let bytes: [UInt8]
    switch kind {
    case .sha512: bytes = Array(SHA512.hash(data: data))
    case .md5: bytes = Array(Insecure.MD5.hash(data: data))
    default: bytes = Array(SHA256.hash(data: data))
    }
    return bytes.map { String(format: "%02x", $0) }.joined()
  }

  public static func base64Encode(_ text: String) -> String {
    Data(text.utf8).base64EncodedString()
  }

  public static func base64Decode(_ text: String) throws -> String {
    guard let data = Data(base64Encoded: text.trimmingCharacters(in: .whitespacesAndNewlines))
    else { throw SmallUtilityError.invalidBase64 }
    guard let value = String(data: data, encoding: .utf8) else {
      throw SmallUtilityError.invalidUTF8
    }
    return value
  }

  public static func jwtDecode(_ token: String) throws -> String {
    let segments = token.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: ".")
    guard segments.count >= 2,
      let header = decodeBase64URL(String(segments[0])),
      let payload = decodeBase64URL(String(segments[1]))
    else { throw SmallUtilityError.invalidJWT }
    let objects = try [header, payload].map { data -> Any in
      try JSONSerialization.jsonObject(with: data)
    }
    let labels = ["Header", "Payload"]
    return try zip(labels, objects).map { label, object in
      let data = try JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys])
      return "\(label):\n" + (String(data: data, encoding: .utf8) ?? "")
    }.joined(separator: "\n\n")
  }

  public static func urlEncode(_ text: String) -> String {
    text.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? text
  }

  public static func urlDecode(_ text: String) throws -> String {
    guard let value = text.removingPercentEncoding else {
      throw SmallUtilityError.invalidURLPercentEncoding
    }
    return value
  }

  public static func json(_ text: String, pretty: Bool) throws -> String {
    do {
      let object = try JSONSerialization.jsonObject(with: Data(text.utf8), options: [.fragmentsAllowed])
      let options: JSONSerialization.WritingOptions = pretty
        ? [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        : [.sortedKeys, .withoutEscapingSlashes]
      let data = try JSONSerialization.data(withJSONObject: object, options: options)
      return String(data: data, encoding: .utf8) ?? ""
    } catch {
      throw SmallUtilityError.invalidJSON(error.localizedDescription)
    }
  }

  public static func sql(_ text: String) -> String {
    let lineStarters = [
      "SELECT", "FROM", "WHERE", "GROUP BY", "ORDER BY", "HAVING", "LIMIT", "OFFSET",
      "INSERT INTO", "VALUES", "UPDATE", "SET", "DELETE FROM", "LEFT JOIN", "RIGHT JOIN",
      "INNER JOIN", "OUTER JOIN", "JOIN", "UNION", "RETURNING",
    ]
    var value = text.trimmingCharacters(in: .whitespacesAndNewlines)
      .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
    for keyword in lineStarters.sorted(by: { $0.count > $1.count }) {
      value = value.replacingOccurrences(
        of: #"(?i)\s+\#(keyword)\b"#,
        with: "\n\(keyword)",
        options: .regularExpression
      )
    }
    value = value.replacingOccurrences(
      of: #"(?i)\s+(AND|OR)\s+"#, with: "\n  $1 ", options: .regularExpression)
    return value
  }

  public static func lorem(paragraphs: Int = 1) -> String {
    let paragraph = "Lorem ipsum dolor sit amet, consectetur adipiscing elit. Sed do eiusmod tempor incididunt ut labore et dolore magna aliqua. Ut enim ad minim veniam, quis nostrud exercitation ullamco laboris nisi ut aliquip ex ea commodo consequat."
    return Array(repeating: paragraph, count: min(20, max(1, paragraphs)))
      .joined(separator: "\n\n")
  }

  public static func systemOverview() -> String {
    let info = ProcessInfo.processInfo
    let uptime = Int(info.systemUptime)
    return [
      "macOS: \(info.operatingSystemVersionString)",
      "Processors: \(info.processorCount) logical / \(info.activeProcessorCount) active",
      String(format: "Physical memory: %.1f GB", Double(info.physicalMemory) / 1_073_741_824),
      "Uptime: \(uptime / 86_400)d \((uptime % 86_400) / 3_600)h \((uptime % 3_600) / 60)m",
    ].joined(separator: "\n")
  }

  private static func decodeBase64URL(_ value: String) -> Data? {
    var normalized = value.replacingOccurrences(of: "-", with: "+")
      .replacingOccurrences(of: "_", with: "/")
    normalized += String(repeating: "=", count: (4 - normalized.count % 4) % 4)
    return Data(base64Encoded: normalized)
  }
}
