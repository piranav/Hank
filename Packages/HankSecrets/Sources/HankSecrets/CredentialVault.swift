import Foundation
import Security

public struct SecretID: RawRepresentable, Hashable, Codable, Sendable, ExpressibleByStringLiteral {
  public let rawValue: String

  public init(rawValue: String) { self.rawValue = rawValue }
  public init(stringLiteral value: String) { rawValue = value }
}

public enum CredentialVaultError: LocalizedError, Sendable, Equatable {
  case invalidIdentifier
  case encodingFailed
  case keychainStatus(OSStatus)

  public var errorDescription: String? {
    switch self {
    case .invalidIdentifier:
      "The secret identifier is invalid."
    case .encodingFailed:
      "The credential could not be encoded."
    case .keychainStatus(let status):
      SecCopyErrorMessageString(status, nil) as String?
        ?? "Keychain returned status \(status)."
    }
  }
}

public protocol CredentialVault: Sendable {
  func set(_ value: String, for id: SecretID) async throws
  func value(for id: SecretID) async throws -> String?
  func remove(_ id: SecretID) async throws
  func contains(_ id: SecretID) async throws -> Bool
}

/// Device-local storage for provider credentials. Values are never synchronizable and
/// are available only while the current user session is unlocked.
public actor KeychainCredentialVault: CredentialVault {
  public let service: String

  public init(service: String = "com.piranav.Hank.ai") {
    self.service = service
  }

  public func set(_ value: String, for id: SecretID) throws {
    try Self.validate(id)
    guard let data = value.data(using: .utf8) else {
      throw CredentialVaultError.encodingFailed
    }

    let match = baseQuery(id)
    let attributes: [CFString: Any] = [
      kSecValueData: data,
      kSecAttrAccessible: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
      kSecAttrSynchronizable: false,
    ]
    let updateStatus = SecItemUpdate(match as CFDictionary, attributes as CFDictionary)
    if updateStatus == errSecSuccess { return }
    guard updateStatus == errSecItemNotFound else {
      throw CredentialVaultError.keychainStatus(updateStatus)
    }

    var insertion = match
    for (key, value) in attributes { insertion[key] = value }
    let addStatus = SecItemAdd(insertion as CFDictionary, nil)
    guard addStatus == errSecSuccess else {
      throw CredentialVaultError.keychainStatus(addStatus)
    }
  }

  public func value(for id: SecretID) throws -> String? {
    try Self.validate(id)
    var query = baseQuery(id)
    query[kSecReturnData] = true
    query[kSecMatchLimit] = kSecMatchLimitOne
    var result: CFTypeRef?
    let status = SecItemCopyMatching(query as CFDictionary, &result)
    if status == errSecItemNotFound { return nil }
    guard status == errSecSuccess, let data = result as? Data else {
      throw CredentialVaultError.keychainStatus(status)
    }
    guard let value = String(data: data, encoding: .utf8) else {
      throw CredentialVaultError.encodingFailed
    }
    return value
  }

  public func remove(_ id: SecretID) throws {
    try Self.validate(id)
    let status = SecItemDelete(baseQuery(id) as CFDictionary)
    guard status == errSecSuccess || status == errSecItemNotFound else {
      throw CredentialVaultError.keychainStatus(status)
    }
  }

  public func contains(_ id: SecretID) throws -> Bool {
    try Self.validate(id)
    var query = baseQuery(id)
    query[kSecReturnData] = false
    query[kSecMatchLimit] = kSecMatchLimitOne
    let status = SecItemCopyMatching(query as CFDictionary, nil)
    if status == errSecItemNotFound { return false }
    guard status == errSecSuccess else {
      throw CredentialVaultError.keychainStatus(status)
    }
    return true
  }

  private func baseQuery(_ id: SecretID) -> [CFString: Any] {
    [
      kSecClass: kSecClassGenericPassword,
      kSecAttrService: service,
      kSecAttrAccount: id.rawValue,
      kSecAttrSynchronizable: false,
    ]
  }

  private nonisolated static func validate(_ id: SecretID) throws {
    let trimmed = id.rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty, trimmed.utf8.count <= 512 else {
      throw CredentialVaultError.invalidIdentifier
    }
  }
}

public actor InMemoryCredentialVault: CredentialVault {
  private var values: [SecretID: String] = [:]

  public init(values: [SecretID: String] = [:]) { self.values = values }

  public func set(_ value: String, for id: SecretID) { values[id] = value }
  public func value(for id: SecretID) -> String? { values[id] }
  public func remove(_ id: SecretID) { values[id] = nil }
  public func contains(_ id: SecretID) -> Bool { values[id] != nil }
}
