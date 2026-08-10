import Foundation

public struct CalculatorEvaluation: Hashable, Sendable {
  public let expression: String
  public let value: Double
  public let displayValue: String
  public let rateDate: String?

  public init(expression: String, value: Double, displayValue: String, rateDate: String? = nil) {
    self.expression = expression
    self.value = value
    self.displayValue = displayValue
    self.rateDate = rateDate
  }
}

public enum CalculatorError: LocalizedError, Sendable, Equatable {
  case invalidToken(String)
  case unexpectedToken
  case unknownIdentifier(String)
  case divisionByZero
  case invalidFactorial
  case incompatibleUnits(String, String)
  case currencyRatesUnavailable

  public var errorDescription: String? {
    switch self {
    case .invalidToken(let token): "Calculator could not read “\(token)”."
    case .unexpectedToken: "The expression is incomplete."
    case .unknownIdentifier(let identifier): "Unknown value or function “\(identifier)”."
    case .divisionByZero: "Division by zero is undefined."
    case .invalidFactorial: "Factorial requires a non-negative whole number."
    case .incompatibleUnits(let from, let to): "Cannot convert \(from) to \(to)."
    case .currencyRatesUnavailable: "Currency rates are unavailable and no cache exists."
    }
  }
}

public actor CalculatorEngine {
  private var variables: [String: Double] = [:]
  private let currencyRates: CurrencyRateService?

  public init(currencyCacheURL: URL? = nil) {
    currencyRates = currencyCacheURL.map(CurrencyRateService.init(cacheURL:))
  }

  public func evaluate(_ source: String, now: Date = Date()) async throws -> CalculatorEvaluation {
    let expression = source.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !expression.isEmpty else { throw CalculatorError.unexpectedToken }

    if let dateResult = DateExpression.evaluate(expression, now: now) {
      return dateResult
    }
    if let baseResult = try BaseExpression.evaluate(expression, variables: variables) {
      return baseResult
    }
    if let contextualPercentage = try Self.contextualPercentage(
      expression,
      variables: variables
    ) {
      return contextualPercentage
    }
    if let conversion = UnitConversion.parse(expression) {
      if conversion.isCurrency {
        guard let currencyRates else { throw CalculatorError.currencyRatesUnavailable }
        return try await currencyRates.convert(conversion)
      }
      let value = try Self.parseScalar(conversion.valueExpression, variables: variables)
      let converted = try UnitConversion.convert(
        value: value,
        from: conversion.from,
        to: conversion.to
      )
      return CalculatorEvaluation(
        expression: expression,
        value: converted,
        displayValue: "\(Self.format(converted)) \(conversion.to)"
      )
    }

    let assignment = Self.splitAssignment(expression)
    let value = try Self.parseScalar(assignment.expression, variables: variables)
    if let name = assignment.name {
      variables[name] = value
    }
    return CalculatorEvaluation(
      expression: expression,
      value: value,
      displayValue: Self.format(value)
    )
  }

  public func resetSession() {
    variables.removeAll()
  }

  private static func splitAssignment(_ source: String) -> (name: String?, expression: String) {
    guard let match = source.wholeMatch(of: /\s*([A-Za-z][A-Za-z0-9_]*)\s*=\s*(.+)/)
    else { return (nil, source) }
    return (String(match.1).lowercased(), String(match.2))
  }

  private static func parseScalar(_ source: String, variables: [String: Double]) throws -> Double {
    var parser = try PrattParser(source: source, variables: variables)
    return try parser.parse()
  }

  private static func contextualPercentage(
    _ source: String,
    variables: [String: Double]
  ) throws -> CalculatorEvaluation? {
    guard
      let match = source.wholeMatch(
        of: /\s*(.+)\s+([+-])\s+(.+)%\s*/)
    else { return nil }
    let base = try parseScalar(String(match.1), variables: variables)
    let percentage = try parseScalar(String(match.3), variables: variables) / 100
    let value = match.2 == "+" ? base + base * percentage : base - base * percentage
    return CalculatorEvaluation(expression: source, value: value, displayValue: format(value))
  }

  public nonisolated static func format(_ value: Double) -> String {
    guard value.isFinite else { return String(value) }
    if value.rounded() == value, abs(value) < 9_007_199_254_740_992 {
      return String(format: "%.0f", value)
    }
    return value.formatted(
      .number.precision(.significantDigits(1...12)).grouping(.automatic)
    )
  }
}

private enum CalculatorToken: Equatable {
  case number(Double)
  case identifier(String)
  case plus, minus, multiply, divide, modulo, power, percent, factorial
  case leftParen, rightParen, comma, end
}

private struct CalculatorLexer {
  private let characters: [Character]
  private var index = 0

  init(_ source: String) {
    characters = Array(source)
  }

  mutating func tokenize() throws -> [CalculatorToken] {
    var tokens: [CalculatorToken] = []
    while index < characters.count {
      let character = characters[index]
      if character.isWhitespace {
        index += 1
        continue
      }
      if character.isNumber || character == "." {
        tokens.append(.number(try readNumber()))
        continue
      }
      if character.isLetter || character == "_" {
        let identifier = readIdentifier().lowercased()
        tokens.append(
          ["mod", "modulo", "remainder", "rem"].contains(identifier)
            ? .modulo : .identifier(identifier)
        )
        continue
      }
      index += 1
      switch character {
      case "+": tokens.append(.plus)
      case "-", "−": tokens.append(.minus)
      case "*", "×": tokens.append(.multiply)
      case "/", "÷": tokens.append(.divide)
      case "^": tokens.append(.power)
      case "%": tokens.append(.percent)
      case "!": tokens.append(.factorial)
      case "(": tokens.append(.leftParen)
      case ")": tokens.append(.rightParen)
      case ",": tokens.append(.comma)
      default: throw CalculatorError.invalidToken(String(character))
      }
    }
    tokens.append(.end)
    return tokens
  }

  private mutating func readIdentifier() -> String {
    let start = index
    while index < characters.count,
      characters[index].isLetter || characters[index].isNumber || characters[index] == "_"
    {
      index += 1
    }
    return String(characters[start..<index])
  }

  private mutating func readNumber() throws -> Double {
    let start = index
    if characters[index] == "0", index + 1 < characters.count {
      let prefix = characters[index + 1].lowercased()
      if prefix == "x" || prefix == "b" || prefix == "o" {
        index += 2
        let digitsStart = index
        while index < characters.count, characters[index].isHexDigit { index += 1 }
        let digits = String(characters[digitsStart..<index])
        let radix = prefix == "x" ? 16 : (prefix == "b" ? 2 : 8)
        guard !digits.isEmpty, let value = UInt64(digits, radix: radix) else {
          throw CalculatorError.invalidToken(String(characters[start..<index]))
        }
        return Double(value)
      }
    }
    var sawExponent = false
    while index < characters.count {
      let value = characters[index]
      if value.isNumber || value == "." || value == "_" {
        index += 1
      } else if value == "e" || value == "E", !sawExponent {
        sawExponent = true
        index += 1
        if index < characters.count, characters[index] == "+" || characters[index] == "-" {
          index += 1
        }
      } else {
        break
      }
    }
    let token = String(characters[start..<index]).replacingOccurrences(of: "_", with: "")
    guard let value = Double(token) else { throw CalculatorError.invalidToken(token) }
    return value
  }
}

private struct PrattParser {
  private let tokens: [CalculatorToken]
  private let variables: [String: Double]
  private var index = 0

  init(source: String, variables: [String: Double]) throws {
    var lexer = CalculatorLexer(source)
    tokens = try lexer.tokenize()
    self.variables = variables
  }

  mutating func parse() throws -> Double {
    let result = try expression(minimumBindingPower: 0)
    guard current == .end else { throw CalculatorError.unexpectedToken }
    return result
  }

  private var current: CalculatorToken { tokens[index] }

  private var next: CalculatorToken {
    guard index + 1 < tokens.count else { return .end }
    return tokens[index + 1]
  }

  private mutating func advance() -> CalculatorToken {
    let token = current
    index += 1
    return token
  }

  private mutating func expression(minimumBindingPower: Int) throws -> Double {
    var left: Double
    switch advance() {
    case .number(let value):
      left = value
    case .minus:
      left = -(try expression(minimumBindingPower: 30))
    case .plus:
      left = try expression(minimumBindingPower: 30)
    case .leftParen:
      left = try expression(minimumBindingPower: 0)
      guard advance() == .rightParen else { throw CalculatorError.unexpectedToken }
    case .identifier(let name):
      if current == .leftParen {
        _ = advance()
        var arguments: [Double] = []
        if current != .rightParen {
          while true {
            arguments.append(try expression(minimumBindingPower: 0))
            if current != .comma { break }
            _ = advance()
          }
        }
        guard advance() == .rightParen else { throw CalculatorError.unexpectedToken }
        left = try call(name, arguments: arguments)
      } else {
        left = try value(for: name)
      }
    default:
      throw CalculatorError.unexpectedToken
    }

    while true {
      if current == .percent, !Self.canStartExpression(next) {
        guard 70 >= minimumBindingPower else { break }
        _ = advance()
        left /= 100
        continue
      }
      if current == .factorial {
        guard 70 >= minimumBindingPower else { break }
        _ = advance()
        guard left >= 0, left.rounded() == left, left <= 170 else {
          throw CalculatorError.invalidFactorial
        }
        left = left == 0 ? 1 : (1...Int(left)).reduce(1) { $0 * Double($1) }
        continue
      }

      let binding: (left: Int, right: Int)
      switch current {
      case .plus, .minus: binding = (10, 11)
      case .multiply, .divide, .modulo, .percent: binding = (20, 21)
      case .power: binding = (40, 39)
      default: return left
      }
      guard binding.left >= minimumBindingPower else { return left }
      let operation = advance()
      let right = try expression(minimumBindingPower: binding.right)
      switch operation {
      case .plus: left += right
      case .minus: left -= right
      case .multiply: left *= right
      case .divide:
        guard right != 0 else { throw CalculatorError.divisionByZero }
        left /= right
      case .modulo, .percent:
        guard right != 0 else { throw CalculatorError.divisionByZero }
        left.formTruncatingRemainder(dividingBy: right)
      case .power: left = Foundation.pow(left, right)
      default: break
      }
    }
    return left
  }

  private static func canStartExpression(_ token: CalculatorToken) -> Bool {
    switch token {
    case .number, .identifier, .plus, .minus, .leftParen: true
    default: false
    }
  }

  private func value(for name: String) throws -> Double {
    switch name {
    case "pi", "π": return Double.pi
    case "e": return M_E
    default:
      guard let value = variables[name] else { throw CalculatorError.unknownIdentifier(name) }
      return value
    }
  }

  private func call(_ name: String, arguments: [Double]) throws -> Double {
    if name == "min", let value = arguments.min() { return value }
    if name == "max", let value = arguments.max() { return value }
    if name == "pow", arguments.count == 2 {
      return Foundation.pow(arguments[0], arguments[1])
    }
    guard arguments.count == 1, let value = arguments.first else {
      throw CalculatorError.unknownIdentifier(name)
    }
    switch name {
    case "sqrt": return Foundation.sqrt(value)
    case "sin": return Foundation.sin(value)
    case "cos": return Foundation.cos(value)
    case "tan": return Foundation.tan(value)
    case "abs": return Swift.abs(value)
    case "ln": return Foundation.log(value)
    case "log": return Foundation.log10(value)
    case "floor": return Foundation.floor(value)
    case "ceil": return Foundation.ceil(value)
    case "round": return Foundation.round(value)
    default: throw CalculatorError.unknownIdentifier(name)
    }
  }
}

private enum BaseExpression {
  static func evaluate(_ source: String, variables: [String: Double]) throws
    -> CalculatorEvaluation?
  {
    guard
      let match = source.wholeMatch(
        of: /(?i)\s*(.+?)\s+(?:in|to)\s+(binary|bin|octal|oct|hexadecimal|hex|decimal|dec)\s*/)
    else { return nil }
    var parser = try PrattParser(source: String(match.1), variables: variables)
    let value = try parser.parse()
    let integer = Int64(value.rounded())
    let target = String(match.2).lowercased()
    let display: String
    switch target {
    case "binary", "bin": display = "0b" + String(integer, radix: 2)
    case "octal", "oct": display = "0o" + String(integer, radix: 8)
    case "hexadecimal", "hex": display = "0x" + String(integer, radix: 16).uppercased()
    default: display = String(integer)
    }
    return CalculatorEvaluation(expression: source, value: value, displayValue: display)
  }
}

struct ParsedConversion: Sendable {
  let expression: String
  let valueExpression: String
  let from: String
  let to: String
  let isCurrency: Bool
}

private enum UnitConversion {
  private enum Dimension {
    case length, area, volume, mass, speed, duration, information
    case temperature, pressure, power, energy
  }

  private static let factors: [String: (Dimension, Double)] = [
    "m": (.length, 1), "meter": (.length, 1), "meters": (.length, 1),
    "km": (.length, 1_000), "cm": (.length, 0.01), "mm": (.length, 0.001),
    "in": (.length, 0.0254), "inch": (.length, 0.0254), "inches": (.length, 0.0254),
    "ft": (.length, 0.3048), "feet": (.length, 0.3048), "yd": (.length, 0.9144),
    "mi": (.length, 1_609.344), "mile": (.length, 1_609.344),
    "sqm": (.area, 1), "m2": (.area, 1), "sqmeter": (.area, 1),
    "sqkm": (.area, 1_000_000), "km2": (.area, 1_000_000),
    "sqcm": (.area, 0.0001), "cm2": (.area, 0.0001),
    "sqft": (.area, 0.092_903_04), "ft2": (.area, 0.092_903_04),
    "sqin": (.area, 0.000_645_16), "in2": (.area, 0.000_645_16),
    "acre": (.area, 4_046.856_422_4), "hectare": (.area, 10_000),
    "l": (.volume, 1), "liter": (.volume, 1), "liters": (.volume, 1),
    "ml": (.volume, 0.001), "cl": (.volume, 0.01),
    "m3": (.volume, 1_000), "cubicmeter": (.volume, 1_000),
    "gal": (.volume, 3.785_411_784), "gallon": (.volume, 3.785_411_784),
    "qt": (.volume, 0.946_352_946), "pint": (.volume, 0.473_176_473),
    "g": (.mass, 1), "kg": (.mass, 1_000), "lb": (.mass, 453.59237),
    "oz": (.mass, 28.349_523_125), "tonne": (.mass, 1_000_000),
    "mps": (.speed, 1), "kmh": (.speed, 0.277_777_777_8),
    "kph": (.speed, 0.277_777_777_8), "mph": (.speed, 0.44704),
    "knot": (.speed, 0.514_444), "knots": (.speed, 0.514_444),
    "s": (.duration, 1), "sec": (.duration, 1), "min": (.duration, 60),
    "h": (.duration, 3_600), "hr": (.duration, 3_600), "day": (.duration, 86_400),
    "week": (.duration, 604_800), "weeks": (.duration, 604_800),
    "bit": (.information, 0.125), "bits": (.information, 0.125),
    "byte": (.information, 1), "bytes": (.information, 1), "b": (.information, 1),
    "kb": (.information, 1_000), "mb": (.information, 1_000_000),
    "gb": (.information, 1_000_000_000), "tb": (.information, 1_000_000_000_000),
    "kib": (.information, 1_024), "mib": (.information, 1_048_576),
    "gib": (.information, 1_073_741_824), "tib": (.information, 1_099_511_627_776),
    "c": (.temperature, 1), "f": (.temperature, 1), "k": (.temperature, 1),
    "pa": (.pressure, 1), "kpa": (.pressure, 1_000), "mpa": (.pressure, 1_000_000),
    "bar": (.pressure, 100_000), "psi": (.pressure, 6_894.757_293),
    "w": (.power, 1), "kw": (.power, 1_000), "mw": (.power, 1_000_000),
    "hp": (.power, 745.699_872),
    "j": (.energy, 1), "kj": (.energy, 1_000), "mj": (.energy, 1_000_000),
    "wh": (.energy, 3_600), "kwh": (.energy, 3_600_000),
    "cal": (.energy, 4.184), "kcal": (.energy, 4_184),
  ]

  static func parse(_ source: String) -> ParsedConversion? {
    guard
      let match = source.wholeMatch(
        of: /(?i)\s*(.+?)\s+([a-z][a-z0-9]{0,15})\s+(?:in|to)\s+([a-z][a-z0-9]{0,15})\s*/)
    else { return nil }
    let from = String(match.2).lowercased()
    let to = String(match.3).lowercased()
    let hasKnownUnits = factors[from] != nil && factors[to] != nil
    let currencies = !hasKnownUnits && from.count == 3 && to.count == 3 && from != "min"
    guard hasKnownUnits || currencies else { return nil }
    return ParsedConversion(
      expression: source,
      valueExpression: String(match.1),
      from: from,
      to: to,
      isCurrency: currencies
    )
  }

  static func convert(value: Double, from: String, to: String) throws -> Double {
    guard let source = factors[from], let destination = factors[to], source.0 == destination.0
    else {
      throw CalculatorError.incompatibleUnits(from, to)
    }
    if source.0 == .temperature {
      let celsius: Double
      switch from {
      case "f": celsius = (value - 32) * 5 / 9
      case "k": celsius = value - 273.15
      default: celsius = value
      }
      switch to {
      case "f": return celsius * 9 / 5 + 32
      case "k": return celsius + 273.15
      default: return celsius
      }
    }
    return value * source.1 / destination.1
  }
}

private enum DateExpression {
  static func evaluate(_ source: String, now: Date) -> CalculatorEvaluation? {
    let normalized = source.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
    let calendar = Calendar.current
    let formatter = DateFormatter()
    formatter.dateStyle = .medium
    formatter.timeStyle = .short

    if normalized == "today" {
      let date = calendar.startOfDay(for: now)
      return CalculatorEvaluation(
        expression: source,
        value: date.timeIntervalSince1970,
        displayValue: formatter.string(from: date)
      )
    }
    if normalized == "tomorrow" || normalized == "yesterday" {
      let days = normalized == "tomorrow" ? 1 : -1
      guard let date = calendar.date(byAdding: .day, value: days, to: now) else { return nil }
      return CalculatorEvaluation(
        expression: source,
        value: date.timeIntervalSince1970,
        displayValue: formatter.string(from: date)
      )
    }
    if let match = normalized.wholeMatch(
      of: /(today|now)\s*([+-])\s*(\d+)\s*(days?|hours?|minutes?)/)
    {
      let amount = Int(match.3) ?? 0
      let signed = match.2 == "+" ? amount : -amount
      let component: Calendar.Component =
        match.4.hasPrefix("day") ? .day : (match.4.hasPrefix("hour") ? .hour : .minute)
      let base = match.1 == "today" ? calendar.startOfDay(for: now) : now
      guard let date = calendar.date(byAdding: component, value: signed, to: base) else {
        return nil
      }
      return CalculatorEvaluation(
        expression: source,
        value: date.timeIntervalSince1970,
        displayValue: formatter.string(from: date)
      )
    }
    if let match = normalized.wholeMatch(of: /now\s+in\s+(.+)/) {
      guard let zone = resolveZone(String(match.1)) else { return nil }
      formatter.timeZone = zone
      formatter.dateStyle = .medium
      formatter.timeStyle = .long
      return CalculatorEvaluation(
        expression: source,
        value: now.timeIntervalSince1970,
        displayValue: formatter.string(from: now)
      )
    }
    if let match = normalized.wholeMatch(of: /(?:current\s+)?time\s+in\s+(.+)/) {
      guard let zone = resolveZone(String(match.1)) else { return nil }
      formatter.timeZone = zone
      formatter.dateStyle = .medium
      formatter.timeStyle = .long
      return CalculatorEvaluation(
        expression: source,
        value: now.timeIntervalSince1970,
        displayValue: formatter.string(from: now)
      )
    }
    if let match = normalized.wholeMatch(of: /days?\s+until\s+(.+)/),
      let target = parseFutureDate(String(match.1), relativeTo: now, calendar: calendar)
    {
      let start = calendar.startOfDay(for: now)
      let targetStart = calendar.startOfDay(for: target)
      let days = calendar.dateComponents([.day], from: start, to: targetStart).day ?? 0
      return CalculatorEvaluation(
        expression: source,
        value: Double(days),
        displayValue: "\(days) day\(days == 1 ? "" : "s")"
      )
    }
    if let conversion = parseFixedTimeConversion(normalized, now: now) {
      formatter.timeZone = conversion.destinationZone
      formatter.dateFormat = "h:mm a zzz"
      return CalculatorEvaluation(
        expression: source,
        value: conversion.date.timeIntervalSince1970,
        displayValue: formatter.string(from: conversion.date)
      )
    }
    return nil
  }

  private struct FixedTimeConversion {
    let date: Date
    let destinationZone: TimeZone
  }

  private static func parseFixedTimeConversion(_ raw: String, now: Date)
    -> FixedTimeConversion?
  {
    var source = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    if source.hasPrefix("convert ") {
      source.removeFirst("convert ".count)
    }

    for separator in [" to ", " in "] {
      guard let separatorRange = source.range(of: separator, options: .backwards) else {
        continue
      }
      let left = String(source[..<separatorRange.lowerBound])
        .trimmingCharacters(in: .whitespacesAndNewlines)
      let destinationName = String(source[separatorRange.upperBound...])
      guard let destinationZone = resolveZone(destinationName) else { continue }

      if let fromRange = left.range(of: " from ", options: .backwards) {
        let timeText = String(left[..<fromRange.lowerBound])
        let sourceName = String(left[fromRange.upperBound...])
        if let sourceZone = resolveZone(sourceName),
          let date = parseTime(timeText, zone: sourceZone, now: now)
        {
          return FixedTimeConversion(date: date, destinationZone: destinationZone)
        }
      }

      let boundaries = left.indices.filter { left[$0].isWhitespace }
      for boundary in boundaries {
        let timeText = String(left[..<boundary])
          .trimmingCharacters(in: .whitespacesAndNewlines)
        let zoneText = String(left[boundary...])
          .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !timeText.isEmpty,
          let sourceZone = resolveZone(zoneText),
          let date = parseTime(timeText, zone: sourceZone, now: now)
        else { continue }
        return FixedTimeConversion(date: date, destinationZone: destinationZone)
      }
    }
    return nil
  }

  private static func resolveZone(_ raw: String) -> TimeZone? {
    let original = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    let lookupKey = original.lowercased()
      .filter { $0.isLetter || $0.isNumber || $0 == "+" || $0 == "-" || $0 == ":" }
    let aliases: [String: String] = [
      "pt": "America/Los_Angeles", "pacific": "America/Los_Angeles",
      "pacifictime": "America/Los_Angeles", "pacificstandardtime": "America/Los_Angeles",
      "pacificdaylighttime": "America/Los_Angeles",
      "et": "America/New_York", "eastern": "America/New_York",
      "easterntime": "America/New_York", "easternstandardtime": "America/New_York",
      "easterndaylighttime": "America/New_York",
      "ct": "America/Chicago", "central": "America/Chicago",
      "centraltime": "America/Chicago", "centralstandardtime": "America/Chicago",
      "centraldaylighttime": "America/Chicago",
      "mt": "America/Denver", "mountain": "America/Denver",
      "mountaintime": "America/Denver", "mountainstandardtime": "America/Denver",
      "mountaindaylighttime": "America/Denver",
      "indiastandardtime": "Asia/Kolkata", "britishtime": "Europe/London",
    ]
    if let identifier = aliases[lookupKey], let zone = TimeZone(identifier: identifier) {
      return zone
    }
    if let match = lookupKey.wholeMatch(of: /(?:utc|gmt)([+-])(\d{1,2})(?::?(\d{2}))?/),
      let hours = Int(match.2), hours <= 23
    {
      let minutes = match.3.flatMap { Int($0) } ?? 0
      guard minutes < 60 else { return nil }
      let seconds = (hours * 3_600 + minutes * 60) * (match.1 == "+" ? 1 : -1)
      return TimeZone(secondsFromGMT: seconds)
    }
    let query = original.replacingOccurrences(of: " ", with: "_")
    if let abbreviation = TimeZone(abbreviation: query.uppercased()) { return abbreviation }
    if let identifier = TimeZone(identifier: query) { return identifier }
    return TimeZone.knownTimeZoneIdentifiers.compactMap { identifier -> TimeZone? in
      let normalized = identifier.lowercased()
      let tail = identifier.split(separator: "/").last.map(String.init)?.lowercased()
      return normalized == query.lowercased() || tail == query.lowercased()
        ? TimeZone(identifier: identifier) : nil
    }.first
  }

  private static func parseTime(_ raw: String, zone: TimeZone, now: Date) -> Date? {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.timeZone = zone
    formatter.defaultDate = now
    formatter.isLenient = false
    for format in ["h:mm a", "h:mma", "h a", "ha", "HH:mm", "HHmm"] {
      formatter.dateFormat = format
      if let date = formatter.date(from: raw.trimmingCharacters(in: .whitespaces).uppercased()) {
        return date
      }
    }
    return nil
  }

  private static func parseFutureDate(
    _ raw: String,
    relativeTo now: Date,
    calendar: Calendar
  ) -> Date? {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    let formats = ["yyyy-MM-dd", "MMMM d yyyy", "MMM d yyyy", "MMMM d", "MMM d"]
    for format in formats {
      formatter.dateFormat = format
      guard var date = formatter.date(from: raw) else { continue }
      if !format.contains("y") {
        var components = calendar.dateComponents([.month, .day], from: date)
        components.year = calendar.component(.year, from: now)
        guard let candidate = calendar.date(from: components) else { continue }
        date =
          candidate < calendar.startOfDay(for: now)
          ? calendar.date(byAdding: .year, value: 1, to: candidate) ?? candidate
          : candidate
      }
      return date
    }
    return nil
  }
}

private actor CurrencyRateService {
  private struct Cache: Codable, Sendable {
    let fetchedAt: Date
    let rateDate: String
    let rates: [String: Double]
  }

  private let cacheURL: URL
  private var memoryCache: Cache?
  private let endpoint = URL(
    string: "https://www.ecb.europa.eu/stats/eurofxref/eurofxref-daily.xml")!

  init(cacheURL: URL) {
    self.cacheURL = cacheURL
  }

  func convert(_ conversion: ParsedConversion) async throws -> CalculatorEvaluation {
    let value = try await CalculatorEngine().evaluate(conversion.valueExpression).value
    let cache = try await rates()
    guard let source = cache.rates[conversion.from.uppercased()],
      let destination = cache.rates[conversion.to.uppercased()]
    else { throw CalculatorError.incompatibleUnits(conversion.from, conversion.to) }
    let result = value / source * destination
    return CalculatorEvaluation(
      expression: conversion.expression,
      value: result,
      displayValue: "\(CalculatorEngine.format(result)) \(conversion.to.uppercased())",
      rateDate: cache.rateDate
    )
  }

  private func rates() async throws -> Cache {
    if let memoryCache, Date().timeIntervalSince(memoryCache.fetchedAt) < 43_200 {
      return memoryCache
    }
    let diskCache = loadCache()
    if let diskCache, Date().timeIntervalSince(diskCache.fetchedAt) < 43_200 {
      memoryCache = diskCache
      return diskCache
    }
    do {
      let (data, response) = try await URLSession.shared.data(from: endpoint)
      guard (response as? HTTPURLResponse)?.statusCode == 200,
        let xml = String(data: data, encoding: .utf8)
      else { throw CalculatorError.currencyRatesUnavailable }
      var rates = ["EUR": 1.0]
      for match in xml.matches(of: /currency='([A-Z]{3})'\s+rate='([0-9.]+)'/) {
        rates[String(match.1)] = Double(match.2)
      }
      let rateDate = xml.firstMatch(of: /time='([0-9-]+)'/).map { String($0.1) } ?? "Unknown"
      guard rates.count > 1 else { throw CalculatorError.currencyRatesUnavailable }
      let cache = Cache(fetchedAt: Date(), rateDate: rateDate, rates: rates)
      try? FileManager.default.createDirectory(
        at: cacheURL.deletingLastPathComponent(), withIntermediateDirectories: true)
      try? JSONEncoder().encode(cache).write(to: cacheURL, options: .atomic)
      memoryCache = cache
      return cache
    } catch {
      if let diskCache {
        memoryCache = diskCache
        return diskCache
      }
      throw CalculatorError.currencyRatesUnavailable
    }
  }

  private func loadCache() -> Cache? {
    guard let data = try? Data(contentsOf: cacheURL) else { return nil }
    return try? JSONDecoder().decode(Cache.self, from: data)
  }
}
