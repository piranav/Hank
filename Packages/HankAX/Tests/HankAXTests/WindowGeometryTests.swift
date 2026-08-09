import CoreGraphics
import Testing
@testable import HankAX

@Suite("Window geometry")
struct WindowGeometryTests {
  @Test func halvesAndAlmostMaximizeUseVisibleFrame() {
    let visible = WindowFrame(x: -1000, y: 40, width: 1000, height: 760)
    let current = WindowFrame(x: -800, y: 100, width: 500, height: 500)
    #expect(
      WindowGeometry.targetFrame(for: .leftHalf, current: current, visibleFrame: visible)
        == WindowFrame(x: -1000, y: 40, width: 500, height: 760)
    )
    #expect(
      WindowGeometry.targetFrame(for: .almostMaximize, current: current, visibleFrame: visible)
        == WindowFrame(x: -950, y: 78, width: 900, height: 684)
    )
  }

  @Test func coordinateConversionRoundTripsAcrossDisplays() {
    let appKit = WindowFrame(x: 120, y: -800, width: 900, height: 700)
    let ax = WindowGeometry.axFrame(fromAppKit: appKit, primaryDisplayTop: 1080)
    #expect(WindowGeometry.appKitFrame(fromAX: ax, primaryDisplayTop: 1080) == appKit)
  }

  @Test func titleGlobsAreCaseInsensitive() {
    #expect(WindowTitleMatcher.matches("Project — README", pattern: "*readme"))
    #expect(!WindowTitleMatcher.matches("Project — Tests", pattern: "*readme"))
  }

  @Test func displaysOrderLeftToRightThenTopToBottom() {
    let screens = [
      screen(id: 3, x: 0, y: -900),
      screen(id: 2, x: 0, y: 0),
      screen(id: 1, x: -1200, y: 0),
    ]
    #expect(WindowGeometry.orderedScreens(screens).map(\.id) == [1, 2, 3])
  }

  @Test func normalizedFramesValidateBoundsAndResolveOnNegativeOrigins() {
    let visible = WindowFrame(x: -1400, y: 25, width: 1200, height: 800)
    let normalized = NormalizedWindowFrame(x: 0.1, y: 0.2, width: 0.5, height: 0.6)
    #expect(normalized.isValid)
    #expect(
      normalized.resolved(in: visible)
        == WindowFrame(x: -1280, y: 185, width: 600, height: 480)
    )
    #expect(!NormalizedWindowFrame(x: 0.8, y: 0, width: 0.3, height: 1).isValid)
    #expect(!NormalizedWindowFrame(x: 0, y: 0, width: 0.01, height: 1).isValid)
  }

  private func screen(id: UInt32, x: Double, y: Double) -> ScreenSnapshot {
    let frame = WindowFrame(x: x, y: y, width: 1200, height: 900)
    return ScreenSnapshot(
      id: id,
      persistentIdentifier: "display.\(id)",
      frame: frame,
      visibleFrame: frame,
      isPrimary: id == 2
    )
  }
}
