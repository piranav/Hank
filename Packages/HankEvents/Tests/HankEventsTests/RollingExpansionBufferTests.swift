import Testing

@testable import HankEvents

@Suite struct RollingExpansionBufferTests {
  @Test func expandsOnlyAfterDelimiterAndKeepsLongestKeyword() {
    var buffer = RollingExpansionBuffer(keywords: ["sig", "mysig"])
    for character in "mysig" {
      #expect(buffer.consume(character: character) == nil)
    }
    #expect(buffer.consume(character: " ") == ExpansionMatch(keyword: "mysig", delimiter: " "))
  }

  @Test func modifierChordsAndMouseStyleResetsPreventExpansion() {
    var buffer = RollingExpansionBuffer(keywords: ["sig"])
    for character in "sig" { _ = buffer.consume(character: character) }
    _ = buffer.consume(character: "x", hasModifierChord: true)
    #expect(buffer.consume(character: " ") == nil)
  }
}
