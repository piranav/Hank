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

@Suite struct DoubleTapModifierDetectorTests {
  @Test func firesOnlyForTwoCompleteTapsInsideInterval() {
    var detector = DoubleTapModifierDetector(maximumInterval: 0.30)
    let firstDown = detector.consume(
      isTargetDown: true, hasOtherModifiers: false, timestamp: 1.00)
    let firstUp = detector.consume(
      isTargetDown: false, hasOtherModifiers: false, timestamp: 1.05)
    let secondDown = detector.consume(
      isTargetDown: true, hasOtherModifiers: false, timestamp: 1.25)
    let secondUp = detector.consume(
      isTargetDown: false, hasOtherModifiers: false, timestamp: 1.30)
    #expect(!firstDown)
    #expect(!firstUp)
    #expect(secondDown)
    #expect(!secondUp)
  }

  @Test func rejectsSlowTapsAndModifierChords() {
    var detector = DoubleTapModifierDetector(maximumInterval: 0.30)
    _ = detector.consume(isTargetDown: true, hasOtherModifiers: false, timestamp: 1.00)
    _ = detector.consume(isTargetDown: false, hasOtherModifiers: false, timestamp: 1.05)
    let slowTap = detector.consume(
      isTargetDown: true, hasOtherModifiers: false, timestamp: 1.50)
    _ = detector.consume(isTargetDown: false, hasOtherModifiers: false, timestamp: 1.55)
    let chord = detector.consume(
      isTargetDown: true, hasOtherModifiers: true, timestamp: 1.60)
    let afterChord = detector.consume(
      isTargetDown: true, hasOtherModifiers: false, timestamp: 1.70)
    #expect(!slowTap)
    #expect(!chord)
    #expect(!afterChord)
  }
}
