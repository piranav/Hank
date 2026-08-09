import Foundation

public struct ExpansionMatch: Hashable, Sendable {
  public let keyword: String
  public let delimiter: Character

  public init(keyword: String, delimiter: Character) {
    self.keyword = keyword
    self.delimiter = delimiter
  }
}

public struct RollingExpansionBuffer: Sendable {
  private var characters = ""
  private var keywords: Set<String>
  private let maximumLength: Int
  public var delimiters: Set<Character>

  public init(
    keywords: Set<String> = [],
    delimiters: Set<Character> = [" ", "\t", ".", ",", ";", ":", "!", "?"],
    maximumLength: Int = 128
  ) {
    self.keywords = keywords
    self.delimiters = delimiters
    self.maximumLength = maximumLength
  }

  public mutating func replaceKeywords(_ keywords: Set<String>) {
    self.keywords = keywords
    reset()
  }

  public mutating func consume(
    character: Character,
    hasModifierChord: Bool = false
  ) -> ExpansionMatch? {
    if hasModifierChord {
      reset()
      return nil
    }
    if character == "\n" || character == "\r" || character == "\u{1b}" {
      reset()
      return nil
    }
    if delimiters.contains(character) {
      let match =
        keywords
        .filter { characters.hasSuffix($0) }
        .max(by: { $0.count < $1.count })
      reset()
      return match.map { ExpansionMatch(keyword: $0, delimiter: character) }
    }
    characters.append(character)
    if characters.count > maximumLength {
      characters.removeFirst(characters.count - maximumLength)
    }
    return nil
  }

  public mutating func deleteBackward() {
    if !characters.isEmpty { characters.removeLast() }
  }

  public mutating func reset() {
    characters.removeAll(keepingCapacity: true)
  }
}
