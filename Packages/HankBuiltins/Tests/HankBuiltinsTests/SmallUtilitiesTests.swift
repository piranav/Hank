import Foundation
import Testing

@testable import HankBuiltins

@Suite("Small utility transforms")
struct SmallUtilitiesTests {
  @Test func base64JSONAndURLRoundTrip() throws {
    let source = "Hank & Swift 🟠"
    #expect(try SmallUtilityTransforms.base64Decode(SmallUtilityTransforms.base64Encode(source)) == source)
    #expect(try SmallUtilityTransforms.urlDecode(SmallUtilityTransforms.urlEncode(source)) == source)
    #expect(try SmallUtilityTransforms.json("{\"b\":2,\"a\":1}", pretty: false) == "{\"a\":1,\"b\":2}")
  }

  @Test func jwtDecodeIsExplicitlyPayloadOnly() throws {
    let header = SmallUtilityTransforms.base64Encode("{\"alg\":\"none\"}")
      .replacingOccurrences(of: "=", with: "")
    let payload = SmallUtilityTransforms.base64Encode("{\"sub\":\"hank\"}")
      .replacingOccurrences(of: "=", with: "")
    let decoded = try SmallUtilityTransforms.jwtDecode("\(header).\(payload).unsigned")
    #expect(decoded.contains("Header:"))
    #expect(decoded.contains("\"sub\" : \"hank\""))
  }

  @Test func hashesAreStableAndLegacyIsClearlyCatalogued() async throws {
    #expect(SmallUtilityTransforms.hash("abc", kind: .sha256).count == 64)
    #expect(SmallUtilityTransforms.hash("abc", kind: .sha512).count == 128)
    #expect(SmallUtilityTransforms.hash("abc", kind: .md5).count == 32)
    let commands = await SmallUtilityProvider().rootCommands()
    #expect(commands.first(where: { $0.id == SmallUtilityKind.md5.commandID })?.title.contains("Not Secure") == true)
  }

  @Test func generatedPasswordsUseRequestedSafeBounds() throws {
    #expect(try SmallUtilityTransforms.password(length: 24).count == 24)
    #expect(try SmallUtilityTransforms.password(length: 2).count == 8)
  }
}
