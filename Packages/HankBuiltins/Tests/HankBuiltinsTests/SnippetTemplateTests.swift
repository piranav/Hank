import Foundation
import Testing

@testable import HankBuiltins

@Suite struct SnippetTemplateTests {
  @Test func parsesAndRendersSupportedPlaceholders() async throws {
    let template = try SnippetTemplateParser.parse(
      "Hi {argument:name}, {clipboard} {date:yyyy|+1d} {uuid}{cursor}!"
    )
    #expect(template.requiresArguments == ["name"])
    let date = Date(timeIntervalSince1970: 1_700_000_000)
    let rendered = try await SnippetRenderer().render(
      template,
      context: SnippetRenderContext(
        clipboard: "copied",
        arguments: ["name": "Hank"],
        now: date
      )
    )
    #expect(rendered.text.hasPrefix("Hi Hank, copied "))
    #expect(rendered.cursorOffsetFromEnd == 1)
  }

  @Test func supportsArgumentDefaultsAndAttributeCompatibility() async throws {
    let shorthand = try SnippetTemplateParser.parse("Hello {argument:name|friend}")
    let attribute = try SnippetTemplateParser.parse(
      "Hello {argument name=\"name\" default=\"friend\"} on {date format=\"yyyy\" offset=\"+1d\"}"
    )
    #expect(shorthand.argumentDefaults == ["name": "friend"])
    #expect(attribute.argumentDefaults == ["name": "friend"])
    let rendered = try await SnippetRenderer().render(
      shorthand,
      context: SnippetRenderContext()
    )
    #expect(rendered.text == "Hello friend")
  }

  @Test func selectionRendersFromTheTargetContext() async throws {
    let template = try SnippetTemplateParser.parse("{selection}")
    #expect(template.requiresSelection)
    await #expect(throws: SnippetTemplateError.missingSelection) {
      try await SnippetRenderer().render(template, context: SnippetRenderContext())
    }
    let rendered = try await SnippetRenderer().render(
      template,
      context: SnippetRenderContext(selection: "chosen text")
    )
    #expect(rendered.text == "chosen text")
  }

  @Test func shellRequiresTheGlobalGate() async throws {
    let template = try SnippetTemplateParser.parse("{shell:printf hank}")
    #expect(template.requiresShell)
    await #expect(throws: SnippetTemplateError.shellDisabled) {
      try await SnippetRenderer().render(template, context: SnippetRenderContext())
    }
    let rendered = try await SnippetRenderer().render(
      template,
      context: SnippetRenderContext(shellEnabled: true)
    )
    #expect(rendered.text == "hank")
  }
}
