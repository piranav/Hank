import CoreGraphics
import Foundation
import HankKernel
import QuartzCore

/// Pure state machine used by the event-tap wrapper. Keeping timing and modifier
/// validation here makes the shortcut deterministic and independently testable.
public struct DoubleTapModifierDetector: Sendable {
  public let maximumInterval: TimeInterval
  private var isDown = false
  private var lastRelease: TimeInterval?

  public init(maximumInterval: TimeInterval = 0.30) {
    self.maximumInterval = maximumInterval
  }

  public mutating func consume(
    isTargetDown: Bool,
    hasOtherModifiers: Bool,
    timestamp: TimeInterval
  ) -> Bool {
    guard !hasOtherModifiers else {
      reset()
      return false
    }
    if isTargetDown, !isDown {
      isDown = true
      if let lastRelease, timestamp - lastRelease <= maximumInterval,
        timestamp >= lastRelease
      {
        self.lastRelease = nil
        return true
      }
    } else if !isTargetDown, isDown {
      isDown = false
      lastRelease = timestamp
    }
    return false
  }

  public mutating func reset() {
    isDown = false
    lastRelease = nil
  }
}

public final class DoubleTapModifierMonitor: @unchecked Sendable {
  private let lock = NSLock()
  private var tap: CFMachPort?
  private var source: CFRunLoopSource?
  private var modifier: DoubleTapModifier = .disabled
  private var callback: (@Sendable () -> Void)?
  private var detector = DoubleTapModifierDetector()

  public init() {}

  deinit { stop() }

  public func start(
    modifier: DoubleTapModifier,
    callback: @escaping @Sendable () -> Void
  ) -> Bool {
    stop()
    guard modifier != .disabled else { return true }
    guard let tap = CGEvent.tapCreate(
      tap: .cgSessionEventTap,
      place: .headInsertEventTap,
      options: .listenOnly,
      eventsOfInterest: CGEventMask(1 << CGEventType.flagsChanged.rawValue),
      callback: { _, type, event, userInfo in
        guard let userInfo else { return Unmanaged.passUnretained(event) }
        let owner = Unmanaged<DoubleTapModifierMonitor>.fromOpaque(userInfo)
          .takeUnretainedValue()
        owner.handle(type: type, event: event)
        return Unmanaged.passUnretained(event)
      },
      userInfo: Unmanaged.passUnretained(self).toOpaque()
    ) else { return false }

    let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
    lock.withLock {
      self.modifier = modifier
      self.callback = callback
      self.tap = tap
      self.source = source
      detector.reset()
    }
    CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
    CGEvent.tapEnable(tap: tap, enable: true)
    return true
  }

  public func stop() {
    let current = lock.withLock { () -> (CFMachPort?, CFRunLoopSource?) in
      let current = (tap, source)
      tap = nil
      source = nil
      callback = nil
      modifier = .disabled
      detector.reset()
      return current
    }
    if let source = current.1 {
      CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
    }
    if let tap = current.0 {
      CGEvent.tapEnable(tap: tap, enable: false)
      CFMachPortInvalidate(tap)
    }
  }

  private func handle(type: CGEventType, event: CGEvent) {
    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
      lock.withLock { if let tap { CGEvent.tapEnable(tap: tap, enable: true) } }
      return
    }
    guard type == .flagsChanged else { return }
    let now = CACurrentMediaTime()
    let callback: (@Sendable () -> Void)? = lock.withLock {
      let targetFlag = flag(for: modifier)
      let relevantFlags = event.flags.intersection([
        .maskCommand, .maskAlternate, .maskControl, .maskShift,
      ])
      let down = event.flags.contains(targetFlag)
      let fired = detector.consume(
        isTargetDown: down,
        hasOtherModifiers: !(relevantFlags.isEmpty || relevantFlags == targetFlag),
        timestamp: now
      )
      return fired ? self.callback : nil
    }
    callback?()
  }

  private func flag(for modifier: DoubleTapModifier) -> CGEventFlags {
    switch modifier {
    case .command: .maskCommand
    case .option: .maskAlternate
    case .control: .maskControl
    case .shift: .maskShift
    case .disabled: []
    }
  }
}
