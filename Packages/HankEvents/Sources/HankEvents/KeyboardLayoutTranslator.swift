@preconcurrency import Carbon.HIToolbox
import Foundation

public enum KeyboardLayoutTranslator {
  public static func character(
    keyCode: CGKeyCode,
    modifiers: CGEventFlags = []
  ) -> String? {
    guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
      let rawLayout = TISGetInputSourceProperty(
        source,
        kTISPropertyUnicodeKeyLayoutData
      )
    else { return nil }
    let data = Unmanaged<CFData>.fromOpaque(rawLayout).takeUnretainedValue()
    guard let bytes = CFDataGetBytePtr(data) else { return nil }
    let layout = UnsafeRawPointer(bytes).assumingMemoryBound(to: UCKeyboardLayout.self)
    var deadKeyState: UInt32 = 0
    var length = 0
    var characters = [UniChar](repeating: 0, count: 8)
    var carbonModifiers: UInt32 = 0
    if modifiers.contains(.maskShift) { carbonModifiers |= UInt32(shiftKey) }
    if modifiers.contains(.maskAlternate) { carbonModifiers |= UInt32(optionKey) }
    let status = UCKeyTranslate(
      layout,
      UInt16(keyCode),
      UInt16(kUCKeyActionDown),
      (carbonModifiers >> 8) & 0xff,
      UInt32(LMGetKbdType()),
      OptionBits(kUCKeyTranslateNoDeadKeysBit),
      &deadKeyState,
      characters.count,
      &length,
      &characters
    )
    guard status == noErr, length > 0 else { return nil }
    return String(utf16CodeUnits: characters, count: length)
  }
}
