import AppKit
import HankKernel

@MainActor
final class LauncherRowView: NSTableCellView {
  static let identifier = NSUserInterfaceItemIdentifier("HankLauncherRow")

  private let iconView = NSImageView()
  private let titleLabel = NSTextField(labelWithString: "")
  private let subtitleLabel = NSTextField(labelWithString: "")
  private let accessoryLabel = NSTextField(labelWithString: "")
  private let highlightView = NSView()

  override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    identifier = Self.identifier
    wantsLayer = true

    highlightView.wantsLayer = true
    highlightView.layer?.cornerRadius = 9
    highlightView.layer?.backgroundColor = NSColor.clear.cgColor
    highlightView.translatesAutoresizingMaskIntoConstraints = false
    addSubview(highlightView)

    iconView.imageScaling = .scaleProportionallyUpOrDown
    iconView.translatesAutoresizingMaskIntoConstraints = false
    addSubview(iconView)

    titleLabel.font = .systemFont(ofSize: 14, weight: .medium)
    titleLabel.lineBreakMode = .byTruncatingTail
    titleLabel.translatesAutoresizingMaskIntoConstraints = false
    addSubview(titleLabel)

    subtitleLabel.font = .systemFont(ofSize: 11.5)
    subtitleLabel.textColor = .secondaryLabelColor
    subtitleLabel.lineBreakMode = .byTruncatingMiddle
    subtitleLabel.translatesAutoresizingMaskIntoConstraints = false
    addSubview(subtitleLabel)

    accessoryLabel.font = .systemFont(ofSize: 11, weight: .medium)
    accessoryLabel.textColor = .tertiaryLabelColor
    accessoryLabel.alignment = .right
    accessoryLabel.translatesAutoresizingMaskIntoConstraints = false
    addSubview(accessoryLabel)

    NSLayoutConstraint.activate([
      highlightView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 7),
      highlightView.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -7),
      highlightView.topAnchor.constraint(equalTo: topAnchor, constant: 3),
      highlightView.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -3),

      iconView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 18),
      iconView.centerYAnchor.constraint(equalTo: centerYAnchor),
      iconView.widthAnchor.constraint(equalToConstant: 32),
      iconView.heightAnchor.constraint(equalToConstant: 32),

      titleLabel.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 12),
      titleLabel.topAnchor.constraint(equalTo: topAnchor, constant: 10),
      titleLabel.trailingAnchor.constraint(
        lessThanOrEqualTo: accessoryLabel.leadingAnchor, constant: -12),

      subtitleLabel.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),
      subtitleLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 2),
      subtitleLabel.trailingAnchor.constraint(
        lessThanOrEqualTo: accessoryLabel.leadingAnchor, constant: -12),

      accessoryLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -18),
      accessoryLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
      accessoryLabel.widthAnchor.constraint(lessThanOrEqualToConstant: 112),
    ])
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) is not supported")
  }

  func configure(
    result: RankedResult,
    image: NSImage?,
    textScale: Double,
    selected: Bool
  ) {
    iconView.image = image
    titleLabel.attributedStringValue = highlightedTitle(
      result.command.title,
      offsets: result.matchedCharacterOffsets,
      textScale: textScale
    )
    subtitleLabel.stringValue = result.command.subtitle ?? ""
    titleLabel.font = .systemFont(ofSize: 14 * textScale, weight: .medium)
    subtitleLabel.font = .systemFont(ofSize: 11.5 * textScale)

    var accessories: [String] = []
    if result.isFavorite { accessories.append("★") }
    if case .application(let metadata) = result.command.kind, metadata.isRunning {
      accessories.append("Running")
    }
    accessories.append(contentsOf: result.command.accessories.map(\.text))
    accessoryLabel.stringValue = accessories.joined(separator: "  ")
    highlightView.layer?.backgroundColor =
      (selected ? HankPalette.selection : NSColor.clear).cgColor
    setAccessibilityLabel(result.command.title)
    setAccessibilityHelp(result.command.subtitle)
  }

  private func highlightedTitle(_ title: String, offsets: [Int], textScale: Double)
    -> NSAttributedString
  {
    let regularFont = NSFont.systemFont(ofSize: 14 * textScale, weight: .medium)
    let highlightedFont = NSFont.systemFont(ofSize: 14 * textScale, weight: .bold)
    let value = NSMutableAttributedString(
      string: title,
      attributes: [.font: regularFont, .foregroundColor: NSColor.labelColor]
    )
    let characters = Array(title.indices)
    for offset in offsets where characters.indices.contains(offset) {
      let start = characters[offset]
      let end = title.index(after: start)
      let range = NSRange(start..<end, in: title)
      value.addAttributes(
        [.font: highlightedFont, .foregroundColor: HankPalette.accent],
        range: range
      )
    }
    return value
  }
}

@MainActor
final class ActionRowView: NSTableCellView {
  static let identifier = NSUserInterfaceItemIdentifier("HankActionRow")

  private let titleLabel = NSTextField(labelWithString: "")
  private let shortcutLabel = NSTextField(labelWithString: "")
  private let highlightView = NSView()

  override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    identifier = Self.identifier
    highlightView.wantsLayer = true
    highlightView.layer?.cornerRadius = 8
    highlightView.translatesAutoresizingMaskIntoConstraints = false
    addSubview(highlightView)

    titleLabel.font = .systemFont(ofSize: 13.5, weight: .medium)
    titleLabel.translatesAutoresizingMaskIntoConstraints = false
    addSubview(titleLabel)

    shortcutLabel.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
    shortcutLabel.textColor = .tertiaryLabelColor
    shortcutLabel.translatesAutoresizingMaskIntoConstraints = false
    addSubview(shortcutLabel)

    NSLayoutConstraint.activate([
      highlightView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 7),
      highlightView.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -7),
      highlightView.topAnchor.constraint(equalTo: topAnchor, constant: 3),
      highlightView.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -3),
      titleLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 18),
      titleLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
      shortcutLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -18),
      shortcutLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
    ])
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) is not supported")
  }

  func configure(action: CommandActionDescriptor, selected: Bool) {
    titleLabel.stringValue = action.title
    titleLabel.textColor = action.role == .destructive ? .systemRed : .labelColor
    shortcutLabel.stringValue = action.shortcutHint ?? ""
    highlightView.layer?.backgroundColor =
      (selected ? HankPalette.selection : NSColor.clear).cgColor
    setAccessibilityLabel(action.title)
  }
}
