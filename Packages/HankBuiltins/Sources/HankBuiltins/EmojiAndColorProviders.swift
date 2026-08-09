import Foundation
import HankKernel
import HankStore

public enum EmojiScope {
  public static let search: CommandScopeID = "emoji"
}

public enum ColorScope {
  public static let history: CommandScopeID = "color.history"
}

public enum EmojiActionID {
  public static let paste: CommandActionID = "emoji.paste"
  public static let copy: CommandActionID = "emoji.copy"
  public static let copyShortcode: CommandActionID = "emoji.copy-shortcode"
}

public enum ColorActionID {
  public static let pick: CommandActionID = "color.pick"
  public static let copyHex: CommandActionID = "color.copy-hex"
  public static let copyRGB: CommandActionID = "color.copy-rgb"
  public static let copyHSL: CommandActionID = "color.copy-hsl"
  public static let copyHSB: CommandActionID = "color.copy-hsb"
  public static let copyOKLCH: CommandActionID = "color.copy-oklch"
  public static let copyDisplayP3: CommandActionID = "color.copy-display-p3"
  public static let copyCSS: CommandActionID = "color.copy-css"
  public static let copySwiftUI: CommandActionID = "color.copy-swiftui"
  public static let copyUIColor: CommandActionID = "color.copy-uicolor"
  public static let copyPalette: CommandActionID = "color.copy-palette"
}

public struct EmojiAsset: Hashable, Codable, Sendable {
  public let value: String
  public let name: String
  public let keywords: [String]

  public init(value: String, name: String, keywords: [String]) {
    self.value = value
    self.name = name
    self.keywords = keywords
  }

  public var shortcode: String {
    ":"
      + name.lowercased()
      .replacingOccurrences(of: "&", with: "and")
      .replacing(/[^a-z0-9]+/, with: "_")
      .trimmingCharacters(in: CharacterSet(charactersIn: "_"))
      + ":"
  }
}

public actor EmojiProvider: CommandProvider {
  public let id: ProviderID = "emoji"
  public let scopes: Set<CommandScopeID> = [EmojiScope.search]
  private let repository: GRDBUsageRepository
  private let assets: [EmojiAsset]

  public init(repository: GRDBUsageRepository, assets: [EmojiAsset]? = nil) {
    self.repository = repository
    self.assets = assets ?? Self.loadAssets()
  }

  public func rootCommands() async -> [CommandDescriptor] {
    [Self.rootCommand]
  }

  public nonisolated func search(_ request: ProviderSearchRequest) -> AsyncThrowingStream<
    SearchBatch, Error
  > {
    AsyncThrowingStream { continuation in
      let task = Task {
        let normalizedQuery = SearchNormalization.normalize(request.query)
        let recentValues = (try? await repository.emojiRecents()) ?? []
        let recentOffsets = Dictionary(
          uniqueKeysWithValues: recentValues.enumerated().map { ($0.element, $0.offset) })
        let matching = assets.lazy.filter { asset in
          guard !normalizedQuery.isEmpty else { return recentOffsets[asset.value] != nil }
          let haystack = SearchNormalization.normalize(
            "\(asset.name) \(asset.keywords.joined(separator: " ")) \(asset.shortcode)")
          return haystack.contains(normalizedQuery)
            || Self.isSubsequence(normalizedQuery, of: haystack)
        }
        let results = matching.prefix(request.limit).map { asset in
          let command = CommandDescriptor(
            id: CommandID(
              rawValue:
                "emoji.\(asset.value.unicodeScalars.map { String($0.value, radix: 16) }.joined(separator: "-"))"
            ),
            title: "\(asset.value)  \(asset.name)",
            subtitle: asset.keywords.prefix(5).joined(separator: " · "),
            icon: .emoji(asset.value),
            keywords: asset.keywords,
            kind: .emoji(EmojiMetadata(value: asset.value, shortcode: asset.shortcode)),
            actions: [
              CommandActionDescriptor(id: EmojiActionID.paste, title: "Paste", shortcutHint: "↩"),
              CommandActionDescriptor(id: EmojiActionID.copy, title: "Copy", shortcutHint: "⌘↩"),
              CommandActionDescriptor(id: EmojiActionID.copyShortcode, title: "Copy Shortcode"),
            ]
          )
          return RankedResult(
            command: command,
            score: Double(10_000 - (recentOffsets[asset.value] ?? 10_000)),
            matchedCharacterOffsets: [],
            isFavorite: false
          )
        }
        continuation.yield(
          SearchBatch(
            providerID: id,
            scope: request.scope,
            revision: request.revision,
            results: Array(results)
          ))
        continuation.finish()
      }
      continuation.onTermination = { _ in task.cancel() }
    }
  }

  public static let rootCommand = CommandDescriptor(
    id: "builtin.emoji-symbols",
    title: "Emoji & Symbols",
    subtitle: "Search Unicode 17 emoji and symbols",
    icon: .systemSymbol("face.smiling.fill"),
    keywords: ["unicode", "characters", "smiley", "symbols"],
    mode: .view(EmojiScope.search),
    kind: .scope(EmojiScope.search),
    actions: [CommandActionDescriptor(id: ScopeActionID.open, title: "Open", shortcutHint: "↩")]
  )

  private static func loadAssets() -> [EmojiAsset] {
    var values: [EmojiAsset] = []
    if let url = Bundle.module.url(forResource: "EmojiIndex", withExtension: "json"),
      let data = try? Data(contentsOf: url),
      let decoded = try? JSONDecoder().decode([EmojiAsset].self, from: data)
    {
      values = decoded
    }
    values.append(contentsOf: commonSymbols)
    return values
  }

  private static func isSubsequence(_ needle: String, of haystack: String) -> Bool {
    var iterator = haystack.makeIterator()
    return needle.allSatisfy { character in
      while let candidate = iterator.next() {
        if candidate == character { return true }
      }
      return false
    }
  }

  private static let commonSymbols: [EmojiAsset] = [
    EmojiAsset(value: "→", name: "right arrow", keywords: ["arrow", "direction"]),
    EmojiAsset(value: "←", name: "left arrow", keywords: ["arrow", "direction"]),
    EmojiAsset(value: "↑", name: "up arrow", keywords: ["arrow", "direction"]),
    EmojiAsset(value: "↓", name: "down arrow", keywords: ["arrow", "direction"]),
    EmojiAsset(value: "↔", name: "left right arrow", keywords: ["arrow"]),
    EmojiAsset(value: "✓", name: "check mark", keywords: ["done", "success"]),
    EmojiAsset(value: "✕", name: "multiplication x", keywords: ["close", "cancel"]),
    EmojiAsset(value: "•", name: "bullet", keywords: ["list", "dot"]),
    EmojiAsset(value: "—", name: "em dash", keywords: ["punctuation", "dash"]),
    EmojiAsset(value: "…", name: "ellipsis", keywords: ["punctuation", "more"]),
    EmojiAsset(value: "©", name: "copyright", keywords: ["legal"]),
    EmojiAsset(value: "®", name: "registered", keywords: ["legal"]),
    EmojiAsset(value: "™", name: "trademark", keywords: ["legal"]),
    EmojiAsset(value: "°", name: "degree", keywords: ["temperature", "angle"]),
    EmojiAsset(value: "±", name: "plus minus", keywords: ["math"]),
    EmojiAsset(value: "≠", name: "not equal", keywords: ["math"]),
    EmojiAsset(value: "≤", name: "less than or equal", keywords: ["math"]),
    EmojiAsset(value: "≥", name: "greater than or equal", keywords: ["math"]),
    EmojiAsset(value: "∞", name: "infinity", keywords: ["math"]),
    EmojiAsset(value: "π", name: "pi", keywords: ["math"]),
  ]
}

public struct ColorValue: Hashable, Codable, Sendable {
  public let red: Double
  public let green: Double
  public let blue: Double
  public let alpha: Double

  public init(red: Double, green: Double, blue: Double, alpha: Double = 1) {
    self.red = min(max(red, 0), 1)
    self.green = min(max(green, 0), 1)
    self.blue = min(max(blue, 0), 1)
    self.alpha = min(max(alpha, 0), 1)
  }

  public init?(hex: String) {
    var value = hex.trimmingCharacters(in: .whitespacesAndNewlines)
    if value.hasPrefix("#") { value.removeFirst() }
    guard value.count == 6 || value.count == 8, let integer = UInt64(value, radix: 16) else {
      return nil
    }
    if value.count == 8 {
      self.init(
        red: Double((integer >> 24) & 0xff) / 255,
        green: Double((integer >> 16) & 0xff) / 255,
        blue: Double((integer >> 8) & 0xff) / 255,
        alpha: Double(integer & 0xff) / 255
      )
    } else {
      self.init(
        red: Double((integer >> 16) & 0xff) / 255,
        green: Double((integer >> 8) & 0xff) / 255,
        blue: Double(integer & 0xff) / 255
      )
    }
  }

  public var hex: String {
    let rgb = String(
      format: "#%02X%02X%02X",
      Int((red * 255).rounded()),
      Int((green * 255).rounded()),
      Int((blue * 255).rounded())
    )
    guard alpha < 0.999 else { return rgb }
    return rgb + String(format: "%02X", Int((alpha * 255).rounded()))
  }

  public var rgb: String {
    if alpha < 0.999 {
      return String(
        format: "rgba(%d, %d, %d, %.3g)",
        Int((red * 255).rounded()), Int((green * 255).rounded()),
        Int((blue * 255).rounded()), alpha)
    }
    return String(
      format: "rgb(%d, %d, %d)",
      Int((red * 255).rounded()), Int((green * 255).rounded()), Int((blue * 255).rounded()))
  }

  public var hsl: String {
    let (hue, saturation, lightness) = hslComponents
    return String(format: "hsl(%.0f, %.1f%%, %.1f%%)", hue, saturation * 100, lightness * 100)
  }

  public var hsb: String {
    let maximum = max(red, green, blue)
    let minimum = min(red, green, blue)
    let delta = maximum - minimum
    let saturation = maximum == 0 ? 0 : delta / maximum
    let hue = hue(maximum: maximum, delta: delta)
    return String(format: "hsb(%.0f, %.1f%%, %.1f%%)", hue, saturation * 100, maximum * 100)
  }

  public var oklch: String {
    let linear = [red, green, blue].map(Self.linearize)
    let l =
      0.412_221_470_8 * linear[0] + 0.536_332_536_3 * linear[1]
      + 0.051_445_992_9 * linear[2]
    let m =
      0.211_903_498_2 * linear[0] + 0.680_699_545_1 * linear[1]
      + 0.107_396_956_6 * linear[2]
    let s =
      0.088_302_461_9 * linear[0] + 0.281_718_837_6 * linear[1]
      + 0.629_978_700_5 * linear[2]
    let lRoot = cbrt(l)
    let mRoot = cbrt(m)
    let sRoot = cbrt(s)
    let lightness = 0.210_454_255_3 * lRoot + 0.793_617_785 * mRoot - 0.004_072_046_8 * sRoot
    let a = 1.977_998_495_1 * lRoot - 2.428_592_205 * mRoot + 0.450_593_709_9 * sRoot
    let b = 0.025_904_037_1 * lRoot + 0.782_771_766_2 * mRoot - 0.808_675_766 * sRoot
    let chroma = sqrt(a * a + b * b)
    let hue = (atan2(b, a) * 180 / .pi + 360).truncatingRemainder(dividingBy: 360)
    return String(format: "oklch(%.1f%% %.4f %.1f)", lightness * 100, chroma, hue)
  }

  public var displayP3: String {
    String(format: "color(display-p3 %.4f %.4f %.4f / %.3g)", red, green, blue, alpha)
  }

  public var css: String { alpha < 0.999 ? rgb : hex }

  public var swiftUI: String {
    String(
      format: "Color(red: %.4f, green: %.4f, blue: %.4f, opacity: %.3g)", red, green, blue, alpha)
  }

  public var uiColor: String {
    String(
      format: "UIColor(red: %.4f, green: %.4f, blue: %.4f, alpha: %.3g)", red, green, blue, alpha)
  }

  public func palette() -> [ColorValue] {
    let (hue, saturation, lightness) = hslComponents
    let shifts = [0.0, 30, -30, 180]
    var values = shifts.map {
      Self.fromHSL(hue: hue + $0, saturation: saturation, lightness: lightness)
    }
    values.append(
      contentsOf: [0.2, 0.35, 0.65, 0.8].map {
        Self.fromHSL(hue: hue, saturation: saturation, lightness: $0)
      })
    return values
  }

  private var hslComponents: (Double, Double, Double) {
    let maximum = max(red, green, blue)
    let minimum = min(red, green, blue)
    let delta = maximum - minimum
    let lightness = (maximum + minimum) / 2
    let saturation = delta == 0 ? 0 : delta / (1 - abs(2 * lightness - 1))
    return (hue(maximum: maximum, delta: delta), saturation, lightness)
  }

  private func hue(maximum: Double, delta: Double) -> Double {
    guard delta != 0 else { return 0 }
    let value: Double
    if maximum == red {
      value = ((green - blue) / delta).truncatingRemainder(dividingBy: 6)
    } else if maximum == green {
      value = (blue - red) / delta + 2
    } else {
      value = (red - green) / delta + 4
    }
    return (value * 60 + 360).truncatingRemainder(dividingBy: 360)
  }

  private static func fromHSL(hue: Double, saturation: Double, lightness: Double) -> ColorValue {
    let normalizedHue = (hue + 360).truncatingRemainder(dividingBy: 360)
    let chroma = (1 - abs(2 * lightness - 1)) * saturation
    let x = chroma * (1 - abs((normalizedHue / 60).truncatingRemainder(dividingBy: 2) - 1))
    let base: (Double, Double, Double)
    switch normalizedHue {
    case 0..<60: base = (chroma, x, 0)
    case 60..<120: base = (x, chroma, 0)
    case 120..<180: base = (0, chroma, x)
    case 180..<240: base = (0, x, chroma)
    case 240..<300: base = (x, 0, chroma)
    default: base = (chroma, 0, x)
    }
    let match = lightness - chroma / 2
    return ColorValue(red: base.0 + match, green: base.1 + match, blue: base.2 + match)
  }

  private static func linearize(_ component: Double) -> Double {
    component <= 0.04045 ? component / 12.92 : pow((component + 0.055) / 1.055, 2.4)
  }
}

public struct ColorProvider: CommandProvider {
  public let id: ProviderID = "color"
  public let scopes: Set<CommandScopeID> = [ColorScope.history]
  private let repository: GRDBUsageRepository

  public init(repository: GRDBUsageRepository) {
    self.repository = repository
  }

  public func rootCommands() async -> [CommandDescriptor] {
    [Self.pickCommand, Self.historyCommand]
  }

  public func search(_ request: ProviderSearchRequest) -> AsyncThrowingStream<SearchBatch, Error> {
    AsyncThrowingStream { continuation in
      let task = Task {
        let colors = (try? await repository.colorHistory(limit: request.limit)) ?? []
        let query = request.query.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        let results = colors.filter { query.isEmpty || $0.lowercased().contains(query) }.compactMap
        {
          Self.result(hex: $0)
        }
        continuation.yield(
          SearchBatch(
            providerID: id,
            scope: request.scope,
            revision: request.revision,
            results: results
          ))
        continuation.finish()
      }
      continuation.onTermination = { _ in task.cancel() }
    }
  }

  public static let pickCommand = CommandDescriptor(
    id: "builtin.color.pick",
    title: "Pick Color",
    subtitle: "Sample a color anywhere on screen",
    icon: .systemSymbol("eyedropper.halffull"),
    keywords: ["sampler", "hex", "rgb", "css"],
    kind: .utility(UtilityMetadata(identifier: "color.pick")),
    actions: [
      CommandActionDescriptor(id: ColorActionID.pick, title: "Pick Color", shortcutHint: "↩")
    ]
  )

  public static let historyCommand = CommandDescriptor(
    id: "builtin.color.history",
    title: "Color History",
    subtitle: "Copy recent colors in multiple formats",
    icon: .systemSymbol("paintpalette.fill"),
    mode: .view(ColorScope.history),
    kind: .scope(ColorScope.history),
    actions: [CommandActionDescriptor(id: ScopeActionID.open, title: "Open", shortcutHint: "↩")]
  )

  public static func result(hex: String) -> RankedResult? {
    guard let color = ColorValue(hex: hex) else { return nil }
    let command = CommandDescriptor(
      id: CommandID(rawValue: "color.\(color.hex)"),
      title: color.hex,
      subtitle: color.rgb,
      icon: .color(color.hex),
      kind: .color(ColorMetadata(hex: color.hex)),
      actions: [
        CommandActionDescriptor(id: ColorActionID.copyHex, title: "Copy HEX", shortcutHint: "↩"),
        CommandActionDescriptor(
          id: ColorActionID.copyRGB, title: "Copy RGB(A)", shortcutHint: "⌘↩"),
        CommandActionDescriptor(id: ColorActionID.copyHSL, title: "Copy HSL"),
        CommandActionDescriptor(id: ColorActionID.copyHSB, title: "Copy HSB"),
        CommandActionDescriptor(id: ColorActionID.copyOKLCH, title: "Copy OKLCH"),
        CommandActionDescriptor(id: ColorActionID.copyDisplayP3, title: "Copy Display-P3"),
        CommandActionDescriptor(id: ColorActionID.copyCSS, title: "Copy CSS"),
        CommandActionDescriptor(id: ColorActionID.copySwiftUI, title: "Copy SwiftUI"),
        CommandActionDescriptor(id: ColorActionID.copyUIColor, title: "Copy UIColor"),
        CommandActionDescriptor(id: ColorActionID.copyPalette, title: "Copy Generated Palette"),
      ]
    )
    return RankedResult(
      command: command,
      score: 1,
      matchedCharacterOffsets: [],
      isFavorite: false
    )
  }
}
