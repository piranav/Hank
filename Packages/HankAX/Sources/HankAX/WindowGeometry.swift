import CoreGraphics
import Foundation

public enum WindowGeometry {
  public static func targetFrame(
    for operation: WindowOperation,
    current: WindowFrame,
    visibleFrame: WindowFrame
  ) -> WindowFrame? {
    let v = visibleFrame
    let halfW = v.width / 2
    let halfH = v.height / 2
    let thirdW = v.width / 3
    switch operation {
    case .leftHalf: return WindowFrame(x: v.x, y: v.y, width: halfW, height: v.height)
    case .rightHalf:
      return WindowFrame(x: v.x + halfW, y: v.y, width: halfW, height: v.height)
    case .topHalf:
      return WindowFrame(x: v.x, y: v.y + halfH, width: v.width, height: halfH)
    case .bottomHalf: return WindowFrame(x: v.x, y: v.y, width: v.width, height: halfH)
    case .topLeftQuarter:
      return WindowFrame(x: v.x, y: v.y + halfH, width: halfW, height: halfH)
    case .topRightQuarter:
      return WindowFrame(x: v.x + halfW, y: v.y + halfH, width: halfW, height: halfH)
    case .bottomLeftQuarter:
      return WindowFrame(x: v.x, y: v.y, width: halfW, height: halfH)
    case .bottomRightQuarter:
      return WindowFrame(x: v.x + halfW, y: v.y, width: halfW, height: halfH)
    case .leftThird: return WindowFrame(x: v.x, y: v.y, width: thirdW, height: v.height)
    case .centerThird:
      return WindowFrame(x: v.x + thirdW, y: v.y, width: thirdW, height: v.height)
    case .rightThird:
      return WindowFrame(x: v.x + 2 * thirdW, y: v.y, width: thirdW, height: v.height)
    case .leftTwoThirds:
      return WindowFrame(x: v.x, y: v.y, width: 2 * thirdW, height: v.height)
    case .rightTwoThirds:
      return WindowFrame(x: v.x + thirdW, y: v.y, width: 2 * thirdW, height: v.height)
    case .maximize: return v
    case .almostMaximize:
      return WindowFrame(
        x: v.x + v.width * 0.05,
        y: v.y + v.height * 0.05,
        width: v.width * 0.9,
        height: v.height * 0.9
      )
    case .center:
      let width = min(current.width, v.width)
      let height = min(current.height, v.height)
      return WindowFrame(
        x: v.x + (v.width - width) / 2,
        y: v.y + (v.height - height) / 2,
        width: width,
        height: height
      )
    case .smaller, .larger:
      let direction = operation == .larger ? 1.0 : -1.0
      let width = min(max(160, current.width + direction * v.width * 0.05), v.width)
      let height = min(max(100, current.height + direction * v.height * 0.05), v.height)
      return clamp(
        WindowFrame(
          x: current.x - (width - current.width) / 2,
          y: current.y - (height - current.height) / 2,
          width: width,
          height: height
        ),
        to: v
      )
    case .restore, .nextDisplay, .previousDisplay, .nextDesktop, .previousDesktop:
      return nil
    }
  }

  public static func clamp(_ frame: WindowFrame, to visibleFrame: WindowFrame) -> WindowFrame {
    var result = frame
    result.width = min(max(1, result.width), visibleFrame.width)
    result.height = min(max(1, result.height), visibleFrame.height)
    result.x = min(max(result.x, visibleFrame.x), visibleFrame.x + visibleFrame.width - result.width)
    result.y = min(max(result.y, visibleFrame.y), visibleFrame.y + visibleFrame.height - result.height)
    return result
  }

  public static func appKitFrame(fromAX frame: WindowFrame, primaryDisplayTop: Double)
    -> WindowFrame
  {
    WindowFrame(
      x: frame.x,
      y: primaryDisplayTop - frame.y - frame.height,
      width: frame.width,
      height: frame.height
    )
  }

  public static func axFrame(fromAppKit frame: WindowFrame, primaryDisplayTop: Double)
    -> WindowFrame
  {
    WindowFrame(
      x: frame.x,
      y: primaryDisplayTop - frame.y - frame.height,
      width: frame.width,
      height: frame.height
    )
  }

  public static func orderedScreens(_ screens: [ScreenSnapshot]) -> [ScreenSnapshot] {
    screens.sorted {
      if $0.frame.x != $1.frame.x { return $0.frame.x < $1.frame.x }
      return $0.frame.y > $1.frame.y
    }
  }

  public static func screen(containing frame: WindowFrame, screens: [ScreenSnapshot])
    -> ScreenSnapshot?
  {
    let center = CGPoint(x: frame.x + frame.width / 2, y: frame.y + frame.height / 2)
    if let containing = screens.first(where: { $0.frame.cgRect.contains(center) }) {
      return containing
    }
    return screens.min { lhs, rhs in
      distance(from: center, to: lhs.frame.cgRect) < distance(from: center, to: rhs.frame.cgRect)
    }
  }

  private static func distance(from point: CGPoint, to rect: CGRect) -> Double {
    let x = min(max(point.x, rect.minX), rect.maxX)
    let y = min(max(point.y, rect.minY), rect.maxY)
    return hypot(point.x - x, point.y - y)
  }
}

public enum WindowTitleMatcher {
  public static func matches(_ title: String, pattern: String?) -> Bool {
    guard let pattern = pattern?.trimmingCharacters(in: .whitespacesAndNewlines),
      !pattern.isEmpty
    else { return true }
    let escaped = NSRegularExpression.escapedPattern(for: pattern)
      .replacingOccurrences(of: "\\*", with: ".*")
      .replacingOccurrences(of: "\\?", with: ".")
    guard let expression = try? NSRegularExpression(
      pattern: "^\(escaped)$",
      options: [.caseInsensitive]
    ) else { return false }
    let range = NSRange(title.startIndex..<title.endIndex, in: title)
    return expression.firstMatch(in: title, range: range) != nil
  }
}
