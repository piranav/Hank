import AppKit
import Foundation

public enum HankAppearance: String, CaseIterable, Codable, Sendable, Identifiable {
  case system
  case light
  case dark

  public var id: String { rawValue }
  public var title: String { rawValue.capitalized }
}

public enum HankPanelSize: String, CaseIterable, Codable, Sendable, Identifiable {
  case compact
  case regular
  case large

  public var id: String { rawValue }
  public var title: String { rawValue.capitalized }

  public var size: NSSize {
    switch self {
    case .compact: NSSize(width: 640, height: 400)
    case .regular: NSSize(width: 720, height: 480)
    case .large: NSSize(width: 820, height: 560)
    }
  }
}

public struct HankVisualConfiguration: Hashable, Sendable {
  public var appearance: HankAppearance
  public var textScale: Double
  public var panelSize: HankPanelSize

  public init(
    appearance: HankAppearance = .system,
    textScale: Double = 1,
    panelSize: HankPanelSize = .regular
  ) {
    self.appearance = appearance
    self.textScale = textScale
    self.panelSize = panelSize
  }
}

public enum HankPalette {
  public static let accent = NSColor(srgbRed: 0.95, green: 0.49, blue: 0.25, alpha: 1)
  public static let selection = NSColor(srgbRed: 0.95, green: 0.49, blue: 0.25, alpha: 0.19)
  public static let charcoal = NSColor(srgbRed: 0.075, green: 0.07, blue: 0.065, alpha: 0.95)
}

@MainActor
public enum HankArtwork {
  public static func monogramImage(size: CGFloat, template: Bool = false) -> NSImage {
    if !template, let applicationIcon = NSApplication.shared.applicationIconImage {
      let image = NSImage(size: NSSize(width: size, height: size), flipped: false) { rect in
        applicationIcon.draw(
          in: rect,
          from: .zero,
          operation: .sourceOver,
          fraction: 1,
          respectFlipped: false,
          hints: [.interpolation: NSImageInterpolation.high]
        )
        return true
      }
      image.isTemplate = false
      return image
    }

    let image = NSImage(size: NSSize(width: size, height: size), flipped: false) { rect in
      let artworkRect = rect.insetBy(dx: size * 0.07, dy: size * 0.035)
      let geometry = spannerHGeometry(in: artworkRect)

      NSColor.black.setFill()
      geometry.silhouette.fill()

      NSGraphicsContext.current?.compositingOperation = .clear
      NSColor.clear.setFill()
      geometry.channels.fill()
      return true
    }
    image.isTemplate = template
    return image
  }

  private static func spannerHGeometry(in rect: NSRect) -> (
    silhouette: NSBezierPath, channels: NSBezierPath
  ) {
    let leftCenterX = rect.minX + rect.width * 0.29
    let rightCenterX = rect.minX + rect.width * 0.71
    let shaftHalfWidth = rect.width * 0.052
    let headHalfWidth = rect.width * 0.12
    let jawInnerHalfWidth = rect.width * 0.055
    let jawDepth = rect.height * 0.18
    let shoulderDepth = rect.height * 0.25
    let bevel = rect.height * 0.055
    let connectorHalfHeight = rect.height * 0.052

    let silhouette = NSBezierPath()
    appendWrench(
      to: silhouette,
      centerX: leftCenterX,
      rect: rect,
      shaftHalfWidth: shaftHalfWidth,
      headHalfWidth: headHalfWidth,
      jawInnerHalfWidth: jawInnerHalfWidth,
      jawDepth: jawDepth,
      shoulderDepth: shoulderDepth,
      bevel: bevel
    )
    appendWrench(
      to: silhouette,
      centerX: rightCenterX,
      rect: rect,
      shaftHalfWidth: shaftHalfWidth,
      headHalfWidth: headHalfWidth,
      jawInnerHalfWidth: jawInnerHalfWidth,
      jawDepth: jawDepth,
      shoulderDepth: shoulderDepth,
      bevel: bevel
    )
    silhouette.append(
      NSBezierPath(
        rect: NSRect(
          x: leftCenterX,
          y: rect.midY - connectorHalfHeight,
          width: rightCenterX - leftCenterX,
          height: connectorHalfHeight * 2
        )))

    let channelWidth = max(0.7, rect.width * 0.035)
    let channelStartY = rect.minY + shoulderDepth * 0.88
    let channelHeight = rect.height - shoulderDepth * 1.76
    let channels = NSBezierPath()
    for centerX in [leftCenterX, rightCenterX] {
      channels.append(
        NSBezierPath(
          rect: NSRect(
            x: centerX - channelWidth / 2,
            y: channelStartY,
            width: channelWidth,
            height: channelHeight
          )))
    }
    channels.append(
      NSBezierPath(
        rect: NSRect(
          x: leftCenterX,
          y: rect.midY - channelWidth / 2,
          width: rightCenterX - leftCenterX,
          height: channelWidth
        )))
    return (silhouette, channels)
  }

  private static func appendWrench(
    to path: NSBezierPath,
    centerX: CGFloat,
    rect: NSRect,
    shaftHalfWidth: CGFloat,
    headHalfWidth: CGFloat,
    jawInnerHalfWidth: CGFloat,
    jawDepth: CGFloat,
    shoulderDepth: CGFloat,
    bevel: CGFloat
  ) {
    path.move(to: NSPoint(x: centerX - jawInnerHalfWidth, y: rect.maxY))
    path.line(
      to: NSPoint(x: centerX - jawInnerHalfWidth, y: rect.maxY - jawDepth * 0.54))
    path.line(to: NSPoint(x: centerX, y: rect.maxY - jawDepth))
    path.line(
      to: NSPoint(x: centerX + jawInnerHalfWidth, y: rect.maxY - jawDepth * 0.54))
    path.line(to: NSPoint(x: centerX + jawInnerHalfWidth, y: rect.maxY))
    path.line(to: NSPoint(x: centerX + headHalfWidth, y: rect.maxY - bevel))
    path.line(
      to: NSPoint(x: centerX + headHalfWidth, y: rect.maxY - jawDepth * 0.72))
    path.line(
      to: NSPoint(x: centerX + shaftHalfWidth, y: rect.maxY - shoulderDepth))
    path.line(
      to: NSPoint(x: centerX + shaftHalfWidth, y: rect.minY + shoulderDepth))
    path.line(
      to: NSPoint(x: centerX + headHalfWidth, y: rect.minY + jawDepth * 0.72))
    path.line(to: NSPoint(x: centerX + headHalfWidth, y: rect.minY + bevel))
    path.line(to: NSPoint(x: centerX + jawInnerHalfWidth, y: rect.minY))
    path.line(
      to: NSPoint(x: centerX + jawInnerHalfWidth, y: rect.minY + jawDepth * 0.54))
    path.line(to: NSPoint(x: centerX, y: rect.minY + jawDepth))
    path.line(
      to: NSPoint(x: centerX - jawInnerHalfWidth, y: rect.minY + jawDepth * 0.54))
    path.line(to: NSPoint(x: centerX - jawInnerHalfWidth, y: rect.minY))
    path.line(to: NSPoint(x: centerX - headHalfWidth, y: rect.minY + bevel))
    path.line(
      to: NSPoint(x: centerX - headHalfWidth, y: rect.minY + jawDepth * 0.72))
    path.line(
      to: NSPoint(x: centerX - shaftHalfWidth, y: rect.minY + shoulderDepth))
    path.line(
      to: NSPoint(x: centerX - shaftHalfWidth, y: rect.maxY - shoulderDepth))
    path.line(
      to: NSPoint(x: centerX - headHalfWidth, y: rect.maxY - jawDepth * 0.72))
    path.line(to: NSPoint(x: centerX - headHalfWidth, y: rect.maxY - bevel))
    path.close()
  }
}
