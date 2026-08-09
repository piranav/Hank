import Foundation

public struct ServerSentEvent: Hashable, Sendable {
  public let event: String?
  public let data: String
  public let id: String?

  public init(event: String?, data: String, id: String?) {
    self.event = event
    self.data = data
    self.id = id
  }
}

public struct ServerSentEventDecoder: Sendable {
  private var buffer = Data()
  private var eventName: String?
  private var eventID: String?
  private var dataLines: [String] = []

  public init() {}

  public mutating func ingest(_ bytes: Data) -> [ServerSentEvent] {
    buffer.append(bytes)
    var output: [ServerSentEvent] = []
    while let newline = buffer.firstIndex(of: 0x0A) {
      var lineData = buffer[..<newline]
      buffer.removeSubrange(...newline)
      if lineData.last == 0x0D { lineData = lineData.dropLast() }
      let line = String(decoding: lineData, as: UTF8.self)
      if let event = consume(line: line) { output.append(event) }
    }
    return output
  }

  public mutating func consume(line: String) -> ServerSentEvent? {
    if line.isEmpty { return dispatch() }
    if line.first == ":" { return nil }
    let pieces = line.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
    let field = String(pieces[0])
    var value = pieces.count > 1 ? String(pieces[1]) : ""
    if value.first == " " { value.removeFirst() }
    switch field {
    case "event": eventName = value
    case "data": dataLines.append(value)
    case "id": eventID = value
    default: break
    }
    return nil
  }

  public mutating func finish() -> [ServerSentEvent] {
    var output: [ServerSentEvent] = []
    if !buffer.isEmpty {
      let line = String(decoding: buffer, as: UTF8.self)
      buffer.removeAll(keepingCapacity: false)
      if let event = consume(line: line) { output.append(event) }
    }
    if let event = dispatch() { output.append(event) }
    return output
  }

  private mutating func dispatch() -> ServerSentEvent? {
    guard !dataLines.isEmpty else {
      eventName = nil
      return nil
    }
    let event = ServerSentEvent(event: eventName, data: dataLines.joined(separator: "\n"), id: eventID)
    eventName = nil
    dataLines.removeAll(keepingCapacity: true)
    return event
  }
}
