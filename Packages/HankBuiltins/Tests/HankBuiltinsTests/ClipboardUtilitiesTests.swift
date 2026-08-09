import AppKit
import Foundation
import Testing

@testable import HankBuiltins

@MainActor
@Suite struct ClipboardUtilitiesTests {
  @Test func transientAndConcealmentMarkersAreRejected() {
    let pasteboard = NSPasteboard(name: .init("HankTests.\(UUID().uuidString)"))
    pasteboard.clearContents()
    let item = NSPasteboardItem()
    item.setString("secret", forType: .string)
    item.setData(Data(), forType: HankPasteboardType.transient)
    pasteboard.writeObjects([item])
    #expect(ClipboardMonitor.hasExcludedMarker(pasteboard))

    pasteboard.clearContents()
    pasteboard.setString("ordinary", forType: .string)
    #expect(!ClipboardMonitor.hasExcludedMarker(pasteboard))
  }

  @Test func hashingIsStableAndSensitiveToPayload() {
    #expect(ClipboardMonitor.hash(Data("hello".utf8)) == ClipboardMonitor.hash(Data("hello".utf8)))
    #expect(ClipboardMonitor.hash(Data("hello".utf8)) != ClipboardMonitor.hash(Data("Hello".utf8)))
  }
}
