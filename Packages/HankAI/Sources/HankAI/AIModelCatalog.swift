import Foundation

/// Versioned, offline fallback metadata. Prices are intentionally nil unless a
/// reviewed dated value is present; the UI must display “Unknown” instead of
/// inferring a cost from a similarly named model.
public enum AIModelCatalog {
  public static let version = 1
  public static let reviewedAt = ISO8601DateFormatter().date(from: "2026-08-09T00:00:00Z")!

  public static let entries: [AIModelDescriptor] = [
    AIModelDescriptor(
      id: "gpt-4.1", providerID: "openai", displayName: "GPT-4.1",
      capabilities: [.streaming, .tools, .structuredOutput, .vision, .tokenCounting],
      contextWindow: 1_047_576
    ),
    AIModelDescriptor(
      id: "claude-sonnet-4-20250514", providerID: "anthropic",
      displayName: "Claude Sonnet 4",
      capabilities: [.streaming, .tools, .vision, .pdfInput, .tokenCounting],
      contextWindow: 200_000
    ),
    AIModelDescriptor(
      id: "gemini-2.5-pro", providerID: "gemini", displayName: "Gemini 2.5 Pro",
      capabilities: [.streaming, .tools, .structuredOutput, .vision, .pdfInput, .tokenCounting],
      contextWindow: 1_048_576
    ),
  ]

  public static func models(providerID: AIProviderID) -> [AIModelDescriptor] {
    entries.filter { $0.providerID == providerID }
  }

  public static func estimatedCost(
    usage: AIUsage,
    model: AIModelDescriptor
  ) -> Decimal? {
    guard let input = model.inputPricePerMillionTokens,
      let output = model.outputPricePerMillionTokens
    else { return nil }
    return Decimal(usage.inputTokens) / 1_000_000 * input
      + Decimal(usage.outputTokens) / 1_000_000 * output
  }
}
