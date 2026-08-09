import Foundation
import Testing
@testable import HankSecrets

@Suite("Credential vault")
struct CredentialVaultTests {
  @Test func inMemoryVaultRoundTripsAndRemovesSecrets() async throws {
    let vault = InMemoryCredentialVault()
    let id: SecretID = "provider.anthropic.api-key"
    #expect(await vault.contains(id) == false)
    await vault.set("sk-ant-secret", for: id)
    #expect(await vault.contains(id))
    #expect(await vault.value(for: id) == "sk-ant-secret")
    await vault.remove(id)
    #expect(await vault.value(for: id) == nil)
  }

  @Test func macOSKeychainRoundTripsWithoutApplicationIdentifierEntitlement() async throws {
    let vault = KeychainCredentialVault(
      service: "com.piranav.Hank.tests.\(UUID().uuidString)")
    let id: SecretID = "provider.test.api-key"
    do {
      try await vault.set("temporary-test-secret", for: id)
      #expect(try await vault.value(for: id) == "temporary-test-secret")
      try await vault.remove(id)
      #expect(try await vault.value(for: id) == nil)
    } catch {
      try? await vault.remove(id)
      throw error
    }
  }
}
