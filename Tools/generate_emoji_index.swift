#!/usr/bin/env swift
import Foundation

struct EmojiAsset: Codable {
  let value: String
  let name: String
  let keywords: [String]
}

final class AnnotationParser: NSObject, XMLParserDelegate {
  var names: [String: String] = [:]
  var keywords: [String: [String]] = [:]
  private var currentCodePoint: String?
  private var currentIsName = false
  private var content = ""

  func parser(
    _ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
    qualifiedName qName: String?, attributes attributeDict: [String: String]
  ) {
    guard elementName == "annotation" else { return }
    currentCodePoint = attributeDict["cp"]
    currentIsName = attributeDict["type"] == "tts"
    content = ""
  }

  func parser(_ parser: XMLParser, foundCharacters string: String) {
    guard currentCodePoint != nil else { return }
    content += string
  }

  func parser(
    _ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?,
    qualifiedName qName: String?
  ) {
    guard elementName == "annotation", let codePoint = currentCodePoint else { return }
    let value = content.trimmingCharacters(in: .whitespacesAndNewlines)
    if currentIsName {
      names[codePoint] = value
    } else {
      keywords[codePoint] = value.split(separator: "|").map {
        $0.trimmingCharacters(in: .whitespacesAndNewlines)
      }
    }
    currentCodePoint = nil
  }
}

guard CommandLine.arguments.count == 4 else {
  FileHandle.standardError.write(
    Data("Usage: generate_emoji_index emoji-test.txt cldr-common output.json\n".utf8))
  exit(2)
}

let emojiTestURL = URL(filePath: CommandLine.arguments[1])
let cldrRoot = URL(filePath: CommandLine.arguments[2], directoryHint: .isDirectory)
let outputURL = URL(filePath: CommandLine.arguments[3])
let annotationParser = AnnotationParser()
for relativePath in ["common/annotations/en.xml", "common/annotationsDerived/en.xml"] {
  let url = cldrRoot.appending(path: relativePath)
  guard let parser = XMLParser(contentsOf: url) else { continue }
  parser.delegate = annotationParser
  parser.parse()
}

let source = try String(contentsOf: emojiTestURL, encoding: .utf8)
var assets: [EmojiAsset] = []
var seen: Set<String> = []
for line in source.split(separator: "\n") {
  guard line.contains("; fully-qualified"), let hash = line.firstIndex(of: "#") else { continue }
  let codePoints = line[..<hash].split(separator: ";")[0]
    .split(whereSeparator: \.isWhitespace)
  guard !codePoints.isEmpty else { continue }
  let scalars = codePoints.compactMap { UInt32($0, radix: 16).flatMap(UnicodeScalar.init) }
  let value = String(String.UnicodeScalarView(scalars))
  guard seen.insert(value).inserted else { continue }
  let comment = line[line.index(after: hash)...]
  let fallbackName = comment.split(separator: " ").dropFirst(2).joined(separator: " ")
  let name = annotationParser.names[value] ?? fallbackName
  let keywords = annotationParser.keywords[value] ?? []
  assets.append(EmojiAsset(value: value, name: name, keywords: keywords))
}

try FileManager.default.createDirectory(
  at: outputURL.deletingLastPathComponent(),
  withIntermediateDirectories: true
)
let encoder = JSONEncoder()
encoder.outputFormatting = [.sortedKeys]
try encoder.encode(assets).write(to: outputURL, options: .atomic)
print("Generated \(assets.count) emoji assets at \(outputURL.path)")
