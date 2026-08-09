import AppKit
import Carbon.HIToolbox
import CoreGraphics
import HankBuiltins
import HankStore

@MainActor
final class ClipboardPasteService {
  struct Snapshot {
    let items: [[NSPasteboard.PasteboardType: Data]]
  }

  enum PasteError: LocalizedError {
    case eventPostingPermissionRequired
    case contentUnavailable

    var errorDescription: String? {
      switch self {
      case .eventPostingPermissionRequired:
        "Pasting requires Accessibility event-posting access. The item was copied instead; enable Hank in System Settings → Privacy & Security → Accessibility."
      case .contentUnavailable:
        "The clipboard item’s content is no longer available."
      }
    }
  }

  private let imageDirectory: URL
  private let restoreDelay: @MainActor () -> Duration

  init(imageDirectory: URL, restoreDelay: @escaping @MainActor () -> Duration) {
    self.imageDirectory = imageDirectory
    self.restoreDelay = restoreDelay
  }

  func copy(_ item: StoredClipboardItem, transient: Bool = false) throws -> Int {
    let pasteboard = NSPasteboard.general
    pasteboard.clearContents()
    let objects = try pasteboardItems(for: item, transient: transient)
    guard pasteboard.writeObjects(objects) else { throw PasteError.contentUnavailable }
    return pasteboard.changeCount
  }

  func paste(_ item: StoredClipboardItem, into target: NSRunningApplication?) async throws {
    let snapshot = snapshotPasteboard()
    let hankChangeCount = try copy(item, transient: true)
    guard CGPreflightPostEventAccess() else {
      throw PasteError.eventPostingPermissionRequired
    }
    target?.activate()
    try await Task.sleep(for: .milliseconds(45))
    postPasteKeystroke()
    try await Task.sleep(for: restoreDelay())
    guard NSPasteboard.general.changeCount == hankChangeCount else { return }
    restore(snapshot)
  }

  func requestEventPostingPermission() {
    _ = CGRequestPostEventAccess()
  }

  private func pasteboardItems(for item: StoredClipboardItem, transient: Bool) throws
    -> [NSPasteboardItem]
  {
    switch item.kind {
    case .text:
      guard let text = item.text else { throw PasteError.contentUnavailable }
      let pasteboardItem = NSPasteboardItem()
      pasteboardItem.setString(text, forType: .string)
      mark(pasteboardItem, transient: transient)
      return [pasteboardItem]
    case .image:
      guard let filename = item.imageFilename,
        let data = try? Data(contentsOf: imageDirectory.appending(path: filename))
      else { throw PasteError.contentUnavailable }
      let pasteboardItem = NSPasteboardItem()
      pasteboardItem.setData(data, forType: .png)
      mark(pasteboardItem, transient: transient)
      return [pasteboardItem]
    case .files:
      guard !item.fileURLs.isEmpty else { throw PasteError.contentUnavailable }
      return item.fileURLs.map { url in
        let pasteboardItem = NSPasteboardItem()
        pasteboardItem.setString(url.absoluteString, forType: .fileURL)
        mark(pasteboardItem, transient: transient)
        return pasteboardItem
      }
    }
  }

  private func mark(_ item: NSPasteboardItem, transient: Bool) {
    guard transient else { return }
    item.setData(Data(), forType: HankPasteboardType.transient)
    item.setData(Data(), forType: HankPasteboardType.systemTransient)
  }

  func snapshotPasteboard() -> Snapshot {
    let items = (NSPasteboard.general.pasteboardItems ?? []).map { item in
      Dictionary(
        uniqueKeysWithValues: item.types.compactMap { type in
          item.data(forType: type).map { (type, $0) }
        })
    }
    return Snapshot(items: items)
  }

  func restore(_ snapshot: Snapshot, ifChangeCountEquals expectedChangeCount: Int? = nil) {
    let pasteboard = NSPasteboard.general
    if let expectedChangeCount, pasteboard.changeCount != expectedChangeCount { return }
    pasteboard.clearContents()
    let items = snapshot.items.map { values in
      let item = NSPasteboardItem()
      for (type, data) in values {
        item.setData(data, forType: type)
      }
      return item
    }
    if !items.isEmpty { pasteboard.writeObjects(items) }
  }

  func postCopyKeystroke() {
    postKey(keyCode: 8, flags: .maskCommand)
  }

  private func postPasteKeystroke() {
    postKey(keyCode: 9, flags: .maskCommand)
  }

  private func postKey(keyCode: CGKeyCode, flags: CGEventFlags) {
    guard let source = CGEventSource(stateID: .combinedSessionState),
      let down = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: true),
      let up = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: false)
    else { return }
    down.flags = flags
    up.flags = flags
    down.post(tap: .cghidEventTap)
    up.post(tap: .cghidEventTap)
  }
}
