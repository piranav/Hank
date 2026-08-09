import Foundation
import Testing

@testable import HankBuiltins

@Suite struct CalculatorTests {
  @Test func precedencePowersAndFactorial() async throws {
    let calculator = CalculatorEngine()
    #expect(try await calculator.evaluate("2 + 3 * 4").value == 14)
    #expect(try await calculator.evaluate("2 ^ 3 ^ 2").value == 512)
    #expect(try await calculator.evaluate("-2 ^ 2").value == -4)
    #expect(try await calculator.evaluate("5!").value == 120)
  }

  @Test func percentagesFunctionsAndVariables() async throws {
    let calculator = CalculatorEngine()
    #expect(try await calculator.evaluate("50%").value == 0.5)
    #expect(try await calculator.evaluate("sqrt(81) + max(2, 4)").value == 13)
    #expect(try await calculator.evaluate("tax = 0.13").value == 0.13)
    #expect(try await calculator.evaluate("100 * tax").value == 13)
    #expect(try await calculator.evaluate("120 + 15%").value == 138)
    #expect(try await calculator.evaluate("120 - 15%").value == 102)
    #expect(try await calculator.evaluate("17 mod 5").value == 2)
    #expect(try await calculator.evaluate("17 MODULO 5").value == 2)
    #expect(try await calculator.evaluate("17 % 5").value == 2)
    #expect(try await calculator.evaluate("100 * 5%").value == 5)
  }

  @Test func unitsTemperaturesAndNumberBases() async throws {
    let calculator = CalculatorEngine()
    #expect(abs(try await calculator.evaluate("1 km in m").value - 1_000) < 0.000_1)
    #expect(abs(try await calculator.evaluate("32 f in c").value) < 0.000_1)
    #expect(try await calculator.evaluate("255 in hex").displayValue == "0xFF")
    #expect(try await calculator.evaluate("0b1010 + 5").value == 15)
    #expect(abs(try await calculator.evaluate("1 sqft in sqm").value - 0.092_903_04) < 0.000_001)
    #expect(abs(try await calculator.evaluate("60 mph in kmh").value - 96.560_64) < 0.001)
    #expect(try await calculator.evaluate("1 kwh in j").value == 3_600_000)
  }

  @Test func naturalDatesAndTimeZones() async throws {
    let calculator = CalculatorEngine()
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(secondsFromGMT: 0)!
    let now = calendar.date(from: DateComponents(year: 2026, month: 8, day: 9, hour: 12))!
    #expect(try await calculator.evaluate("days until 2026-08-20", now: now).value == 11)
    let converted = try await calculator.evaluate("3:00 pm UTC in PST", now: now)
    #expect(converted.displayValue.contains("8:00 AM"))
    let shorthand = try await calculator.evaluate("9am PT to ET", now: now)
    #expect(shorthand.displayValue.contains("12:00 PM"))
    let namedZones = try await calculator.evaluate(
      "3 pm Pacific Time to India Standard Time",
      now: now
    )
    #expect(namedZones.displayValue.contains("3:30 AM"))
    let explicitZones = try await calculator.evaluate(
      "15:00 America/Los_Angeles to Europe/London",
      now: now
    )
    #expect(explicitZones.displayValue.contains("11:00 PM"))
    let fixedOffset = try await calculator.evaluate("9 am UTC to UTC+05:30", now: now)
    #expect(fixedOffset.displayValue.contains("2:30 PM"))
  }

  @Test func datesUseInjectedClock() async throws {
    let calculator = CalculatorEngine()
    let date = Date(timeIntervalSince1970: 1_700_000_000)
    let tomorrow = try await calculator.evaluate("today + 1 day", now: date)
    let calendar = Calendar.current
    let expected = calendar.date(
      byAdding: .day,
      value: 1,
      to: calendar.startOfDay(for: date)
    )!
    #expect(tomorrow.value == expected.timeIntervalSince1970)
  }

  @Test func invalidInputDoesNotProduceAResult() async {
    let calculator = CalculatorEngine()
    await #expect(throws: CalculatorError.self) {
      try await calculator.evaluate("2 +")
    }
  }
}
