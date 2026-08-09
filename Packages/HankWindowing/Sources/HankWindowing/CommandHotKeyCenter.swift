@preconcurrency import Carbon.HIToolbox
import Foundation
import HankKernel

public enum CommandHotKeyError: LocalizedError, Sendable, Equatable {
  case duplicate(HotKey)
  case unavailable(commandID: CommandID, status: OSStatus)

  public var errorDescription: String? {
    switch self {
    case .duplicate:
      "A global shortcut can only be assigned to one Hank command."
    case .unavailable(let commandID, let status):
      "The shortcut for \(commandID.rawValue) is unavailable (OSStatus \(status))."
    }
  }
}

public final class CommandHotKeyCenter: @unchecked Sendable {
  private static let signature: OSType = 0x484E_4B32  // HNK2

  private let lock = NSLock()
  private var eventHandlerReference: EventHandlerRef?
  private var references: [UInt32: EventHotKeyRef] = [:]
  private var commandIDs: [UInt32: CommandID] = [:]
  private var callback: (@Sendable (CommandID) -> Void)?

  public init() {}

  deinit {
    unregisterAll()
  }

  public func replace(
    bindings: [CommandID: HotKey],
    callback: @escaping @Sendable (CommandID) -> Void
  ) throws {
    let uniqueHotKeys = Set(bindings.values)
    guard uniqueHotKeys.count == bindings.count else {
      throw CommandHotKeyError.duplicate(bindings.values.first ?? .optionSpace)
    }
    unregisterAll()
    guard !bindings.isEmpty else { return }

    var eventSpec = EventTypeSpec(
      eventClass: OSType(kEventClassKeyboard),
      eventKind: UInt32(kEventHotKeyPressed)
    )
    let handlerStatus = InstallEventHandler(
      GetApplicationEventTarget(),
      { _, event, userData in
        guard let event, let userData else { return OSStatus(eventNotHandledErr) }
        var hotKeyID = EventHotKeyID()
        let status = GetEventParameter(
          event,
          EventParamName(kEventParamDirectObject),
          EventParamType(typeEventHotKeyID),
          nil,
          MemoryLayout<EventHotKeyID>.size,
          nil,
          &hotKeyID
        )
        guard status == noErr, hotKeyID.signature == CommandHotKeyCenter.signature else {
          return OSStatus(eventNotHandledErr)
        }
        let center = Unmanaged<CommandHotKeyCenter>.fromOpaque(userData).takeUnretainedValue()
        center.invoke(identifier: hotKeyID.id)
        return noErr
      },
      1,
      &eventSpec,
      Unmanaged.passUnretained(self).toOpaque(),
      &eventHandlerReference
    )
    guard handlerStatus == noErr else {
      unregisterAll()
      throw CommandHotKeyError.unavailable(commandID: "unknown", status: handlerStatus)
    }

    lock.lock()
    self.callback = callback
    lock.unlock()

    for (offset, binding) in bindings.sorted(by: { $0.key.rawValue < $1.key.rawValue }).enumerated()
    {
      let identifier = UInt32(offset + 1)
      var reference: EventHotKeyRef?
      let status = RegisterEventHotKey(
        binding.value.keyCode,
        binding.value.modifiers.rawValue,
        EventHotKeyID(signature: Self.signature, id: identifier),
        GetApplicationEventTarget(),
        0,
        &reference
      )
      guard status == noErr, let reference else {
        unregisterAll()
        throw CommandHotKeyError.unavailable(commandID: binding.key, status: status)
      }
      lock.lock()
      references[identifier] = reference
      commandIDs[identifier] = binding.key
      lock.unlock()
    }
  }

  public func unregisterAll() {
    lock.lock()
    let currentReferences = Array(references.values)
    let handler = eventHandlerReference
    references.removeAll()
    commandIDs.removeAll()
    callback = nil
    eventHandlerReference = nil
    lock.unlock()

    for reference in currentReferences {
      UnregisterEventHotKey(reference)
    }
    if let handler {
      RemoveEventHandler(handler)
    }
  }

  private func invoke(identifier: UInt32) {
    lock.lock()
    let commandID = commandIDs[identifier]
    let callback = self.callback
    lock.unlock()
    if let commandID { callback?(commandID) }
  }
}
