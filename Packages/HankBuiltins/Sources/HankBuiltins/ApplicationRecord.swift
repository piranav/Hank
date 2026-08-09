import Foundation
import HankKernel

public struct ApplicationRecord: Identifiable, Hashable, Codable, Sendable {
  public let id: CommandID
  public let displayName: String
  public let bundleIdentifier: String?
  public let bundleURL: URL
  public let version: String?
  public let keywords: [String]

  public init(
    displayName: String,
    bundleIdentifier: String?,
    bundleURL: URL,
    version: String?,
    keywords: [String] = []
  ) {
    self.displayName = displayName
    self.bundleIdentifier = bundleIdentifier
    self.bundleURL = bundleURL.standardizedFileURL
    self.version = version
    self.keywords = keywords
    if let bundleIdentifier, !bundleIdentifier.isEmpty {
      id = CommandID(rawValue: "app.\(bundleIdentifier)")
    } else {
      id = CommandID(rawValue: "app.path.\(StablePathHash.hex(bundleURL.standardizedFileURL.path))")
    }
  }
}

public enum StablePathHash {
  public static func hex(_ value: String) -> String {
    var hash: UInt64 = 14_695_981_039_346_656_037
    for byte in value.utf8 {
      hash ^= UInt64(byte)
      hash &*= 1_099_511_628_211
    }
    return String(hash, radix: 16, uppercase: false)
  }
}
