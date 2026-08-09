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
  }

  @Test func unitsTemperaturesAndNumberBases() async throws {
    let calculator = CalculatorEngine()
    #expect(abs(try await calculator.evaluate("1 km in m").value - 1_000) < 0.000_1)
    #expect(abs(try await calculator.evaluate("32 f in c").value) < 0.000_1)
    #expect(try await calculator.evaluate("255 in hex").displayValue == "0xFF")
    #expect(try await calculator.evaluate("0b1010 + 5").value == 15)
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
