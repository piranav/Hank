import Foundation
import OSLog

public enum HankSignposts {
  public static let log = OSLog(subsystem: "com.piranav.Hank", category: .pointsOfInterest)

  public static func begin(_ name: StaticString) -> OSSignpostID {
    let identifier = OSSignpostID(log: log)
    os_signpost(.begin, log: log, name: name, signpostID: identifier)
    return identifier
  }

  public static func end(_ name: StaticString, id: OSSignpostID) {
    os_signpost(.end, log: log, name: name, signpostID: id)
  }
}

@MainActor
public final class LauncherPerformanceMetrics {
  public private(set) var lastHotKeyToFrameMilliseconds: Double?
  public private(set) var lastQueryMilliseconds: Double?
  public private(set) var indexedApplicationCount = 0

  public init() {}

  public func recordHotKeyToFrame(startedAt: ContinuousClock.Instant) {
    lastHotKeyToFrameMilliseconds = milliseconds(since: startedAt)
  }

  public func recordQuery(startedAt: ContinuousClock.Instant) {
    lastQueryMilliseconds = milliseconds(since: startedAt)
  }

  public func recordIndexedApplicationCount(_ count: Int) {
    indexedApplicationCount = count
  }

  private func milliseconds(since start: ContinuousClock.Instant) -> Double {
    let duration = start.duration(to: .now)
    let components = duration.components
    return Double(components.seconds) * 1_000 + Double(components.attoseconds)
      / 1_000_000_000_000_000
  }
}
