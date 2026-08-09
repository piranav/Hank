@preconcurrency import Carbon.HIToolbox
import Foundation
import HankKernel

public enum HotKeyRegistrationError: LocalizedError, Sendable, Equatable {
  case unavailable(OSStatus)

  public var errorDescription: String? {
    switch self {
    case .unavailable(let status):
      "That shortcut is already in use or unavailable (OSStatus \(status))."
    }
  }
}

public final class GlobalHotKeyRegistrar: @unchecked Sendable {
  private static let signature: OSType = 0x4841_4E4B  // HANK
  private static let identifier: UInt32 = 1

  private let lock = NSLock()
  private var hotKeyReference: EventHotKeyRef?
  private var eventHandlerReference: EventHandlerRef?
  private var callback: (@Sendable () -> Void)?

  public init() {}

  deinit {
    unregister()
  }

  public func register(hotKey: HotKey, callback: @escaping @Sendable () -> Void) throws {
    unregister()

    var eventSpec = EventTypeSpec(
      eventClass: OSType(kEventClassKeyboard),
      eventKind: UInt32(kEventHotKeyPressed)
    )
    let status = InstallEventHandler(
      GetApplicationEventTarget(),
      { _, event, userData in
        guard let userData, let event else { return OSStatus(eventNotHandledErr) }
        var hotKeyID = EventHotKeyID()
        let parameterStatus = GetEventParameter(
          event,
          EventParamName(kEventParamDirectObject),
          EventParamType(typeEventHotKeyID),
          nil,
          MemoryLayout<EventHotKeyID>.size,
          nil,
          &hotKeyID
        )
        guard
          parameterStatus == noErr,
          hotKeyID.signature == GlobalHotKeyRegistrar.signature,
          hotKeyID.id == GlobalHotKeyRegistrar.identifier
        else {
          return OSStatus(eventNotHandledErr)
        }

        let registrar = Unmanaged<GlobalHotKeyRegistrar>
          .fromOpaque(userData)
          .takeUnretainedValue()
        registrar.invokeCallback()
        return noErr
      },
      1,
      &eventSpec,
      Unmanaged.passUnretained(self).toOpaque(),
      &eventHandlerReference
    )
    guard status == noErr else {
      unregister()
      throw HotKeyRegistrationError.unavailable(status)
    }

    var reference: EventHotKeyRef?
    let registrationStatus = RegisterEventHotKey(
      hotKey.keyCode,
      hotKey.modifiers.rawValue,
      EventHotKeyID(signature: Self.signature, id: Self.identifier),
      GetApplicationEventTarget(),
      0,
      &reference
    )
    guard registrationStatus == noErr, let reference else {
      unregister()
      throw HotKeyRegistrationError.unavailable(registrationStatus)
    }

    lock.lock()
    self.callback = callback
    hotKeyReference = reference
    lock.unlock()
  }

  public func unregister() {
    lock.lock()
    let hotKeyReference = self.hotKeyReference
    let eventHandlerReference = self.eventHandlerReference
    self.hotKeyReference = nil
    self.eventHandlerReference = nil
    callback = nil
    lock.unlock()

    if let hotKeyReference {
      UnregisterEventHotKey(hotKeyReference)
    }
    if let eventHandlerReference {
      RemoveEventHandler(eventHandlerReference)
    }
  }

  private func invokeCallback() {
    lock.lock()
    let callback = self.callback
    lock.unlock()
    callback?()
  }
}
