import AppKit
import HankBuiltins
import HankKernel
import HankStore

@MainActor
final class EmojiColorCommandExecutor: CommandExecutor {
  private let repository: GRDBUsageRepository
  private let pasteService: ClipboardPasteService
  private let targetApplication: @MainActor () -> NSRunningApplication?

  init(
    repository: GRDBUsageRepository,
    pasteService: ClipboardPasteService,
    targetApplication: @escaping @MainActor () -> NSRunningApplication?
  ) {
    self.repository = repository
    self.pasteService = pasteService
    self.targetApplication = targetApplication
  }

  func execute(
    action: CommandActionDescriptor,
    for command: CommandDescriptor
  ) async throws -> CommandExecutionResult {
    switch command.kind {
    case .emoji(let metadata):
      return try await executeEmoji(action: action, metadata: metadata)
    case .color(let metadata):
      return try await executeColor(action: action, hex: metadata.hex)
    case .utility(let metadata) where metadata.identifier == "color.pick":
      return try await pickColor()
    default:
      throw CommandExecutionError.unsupportedAction(action.id)
    }
  }

  private func executeEmoji(
    action: CommandActionDescriptor,
    metadata: EmojiMetadata
  ) async throws -> CommandExecutionResult {
    let item = StoredClipboardItem(
      kind: .text,
      text: metadata.value,
      contentHash: ClipboardMonitor.hash(Data(metadata.value.utf8))
    )
    switch action.id {
    case EmojiActionID.paste:
      do {
        try await pasteService.paste(item, into: targetApplication())
      } catch ClipboardPasteService.PasteError.eventPostingPermissionRequired {
        _ = try pasteService.copy(item)
      }
      try await repository.recordEmojiUse(metadata.value)
      return .dismiss
    case EmojiActionID.copy:
      _ = try pasteService.copy(item)
      try await repository.recordEmojiUse(metadata.value)
      return .dismiss
    case EmojiActionID.copyShortcode:
      let shortcode = metadata.shortcode ?? metadata.value
      let shortcodeItem = StoredClipboardItem(
        kind: .text,
        text: shortcode,
        contentHash: ClipboardMonitor.hash(Data(shortcode.utf8))
      )
      _ = try pasteService.copy(shortcodeItem)
      return .dismiss
    default:
      throw CommandExecutionError.unsupportedAction(action.id)
    }
  }

  private func executeColor(action: CommandActionDescriptor, hex: String) async throws
    -> CommandExecutionResult
  {
    guard let color = ColorValue(hex: hex) else {
      throw CommandExecutionError.actionFailed("That color is malformed.")
    }
    let value: String
    switch action.id {
    case ColorActionID.copyHex: value = color.hex
    case ColorActionID.copyRGB: value = color.rgb
    case ColorActionID.copyHSL: value = color.hsl
    case ColorActionID.copyHSB: value = color.hsb
    case ColorActionID.copyOKLCH: value = color.oklch
    case ColorActionID.copyDisplayP3: value = color.displayP3
    case ColorActionID.copyCSS: value = color.css
    case ColorActionID.copySwiftUI: value = color.swiftUI
    case ColorActionID.copyUIColor: value = color.uiColor
    case ColorActionID.copyPalette: value = color.palette().map(\.hex).joined(separator: "\n")
    default: throw CommandExecutionError.unsupportedAction(action.id)
    }
    copy(value)
    try await repository.recordColor(color.hex)
    return .dismiss
  }

  private func pickColor() async throws -> CommandExecutionResult {
    let color = await withCheckedContinuation { continuation in
      let sampler = NSColorSampler()
      sampler.show { selectedColor in continuation.resume(returning: selectedColor) }
    }
    guard let color, let converted = color.usingColorSpace(.extendedSRGB) else {
      return .keepOpen
    }
    let value = ColorValue(
      red: Double(converted.redComponent),
      green: Double(converted.greenComponent),
      blue: Double(converted.blueComponent),
      alpha: Double(converted.alphaComponent)
    )
    copy(value.hex)
    try await repository.recordColor(value.hex)
    return .dismiss
  }

  private func copy(_ value: String) {
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(value, forType: .string)
  }
}
