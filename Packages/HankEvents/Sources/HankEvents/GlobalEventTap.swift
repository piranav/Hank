@preconcurrency import AppKit
@preconcurrency import Carbon.HIToolbox
import Foundation

public enum HankInputEvent: Sendable {
  case keyDown(keyCode: CGKeyCode, flags: CGEventFlags, character: String?)
  case mouse
  case reset
}

public final class GlobalEventTap: @unchecked Sendable {
  private let lock = NSLock()
  private var tap: CFMachPort?
  private var source: CFRunLoopSource?
  private var callback: (@Sendable (HankInputEvent) -> Void)?

  public init() {}

  deinit {
    stop()
  }

  public func start(callback: @escaping @Sendable (HankInputEvent) -> Void) -> Bool {
    stop()
    let mask =
      CGEventMask(1 << CGEventType.keyDown.rawValue)
      | CGEventMask(1 << CGEventType.leftMouseDown.rawValue)
      | CGEventMask(1 << CGEventType.rightMouseDown.rawValue)
      | CGEventMask(1 << CGEventType.otherMouseDown.rawValue)
    guard
      let tap = CGEvent.tapCreate(
        tap: .cgSessionEventTap,
        place: .headInsertEventTap,
        options: .listenOnly,
        eventsOfInterest: mask,
        callback: { _, type, event, userInfo in
          guard let userInfo else { return Unmanaged.passUnretained(event) }
          let owner = Unmanaged<GlobalEventTap>.fromOpaque(userInfo).takeUnretainedValue()
          owner.handle(type: type, event: event)
          return Unmanaged.passUnretained(event)
        },
        userInfo: Unmanaged.passUnretained(self).toOpaque()
      )
    else { return false }
    let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
    lock.withLock {
      self.callback = callback
      self.tap = tap
      self.source = source
    }
    CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
    CGEvent.tapEnable(tap: tap, enable: true)
    return true
  }

  public func stop() {
    let current = lock.withLock { () -> (CFMachPort?, CFRunLoopSource?) in
      let values = (tap, source)
      tap = nil
      source = nil
      callback = nil
      return values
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
    let value: HankInputEvent
    switch type {
    case .tapDisabledByTimeout, .tapDisabledByUserInput:
      lock.withLock { if let tap { CGEvent.tapEnable(tap: tap, enable: true) } }
      value = .reset
    case .leftMouseDown, .rightMouseDown, .otherMouseDown:
      value = .mouse
    case .keyDown:
      let keyCode = CGKeyCode(event.getIntegerValueField(.keyboardEventKeycode))
      value = .keyDown(
        keyCode: keyCode,
        flags: event.flags,
        character: KeyboardLayoutTranslator.character(keyCode: keyCode, modifiers: event.flags)
      )
    default:
      return
    }
    lock.withLock { callback }?(value)
  }
}
