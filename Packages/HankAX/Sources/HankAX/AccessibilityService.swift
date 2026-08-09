@preconcurrency import ApplicationServices
import Foundation
import HankKernel
import OSLog

public actor AccessibilityService {
  private let logger = Logger(subsystem: "com.piranav.Hank", category: "Accessibility")
  private var windowHandles: [String: AXUIElement] = [:]
  private var menuHandles: [String: AXUIElement] = [:]
  private var restoreFrames: [WindowIdentity: [WindowFrame]] = [:]

  public init() {}

  public func captureSelectedText(target: AXTarget) throws -> SelectionCapture {
    try requireTrust()
    let application = AXUIElementCreateApplication(pid_t(target.processIdentifier))
    AXUIElementSetMessagingTimeout(application, 0.75)
    guard let element: AXUIElement = attribute(
      application,
      kAXFocusedUIElementAttribute,
      as: AXUIElement.self
    ) else { throw AXFailure.noFocusedElement }
    guard let text: String = attribute(element, kAXSelectedTextAttribute, as: String.self),
      !text.isEmpty
    else { throw AXFailure.noSelection }
    return SelectionCapture(text: text, method: .accessibility, target: target)
  }

  /// Collapses the focused control's selection at its trailing edge. The
  /// caller can then paste to implement an append operation without reading
  /// or persisting the surrounding document contents.
  public func moveCaretAfterSelection(target: AXTarget) throws {
    try requireTrust()
    let application = AXUIElementCreateApplication(pid_t(target.processIdentifier))
    AXUIElementSetMessagingTimeout(application, 0.75)
    guard let element: AXUIElement = attribute(
      application, kAXFocusedUIElementAttribute, as: AXUIElement.self)
    else { throw AXFailure.noFocusedElement }
    var rawValue: CFTypeRef?
    let copyResult = AXUIElementCopyAttributeValue(
      element, kAXSelectedTextRangeAttribute as CFString, &rawValue)
    guard copyResult == .success, let rawValue,
      CFGetTypeID(rawValue) == AXValueGetTypeID()
    else { throw AXFailure.unsupported("moving the caret after the selected text") }
    let rangeValue = unsafeDowncast(rawValue, to: AXValue.self)
    var range = CFRange()
    guard AXValueGetValue(rangeValue, .cfRange, &range) else {
      throw AXFailure.staleElement
    }
    range.location += range.length
    range.length = 0
    guard let collapsed = AXValueCreate(.cfRange, &range) else {
      throw AXFailure.cannotComplete("moving the caret")
    }
    try set(
      element,
      attribute: kAXSelectedTextRangeAttribute,
      value: collapsed,
      operation: "moving the caret after the selected text"
    )
  }

  public func performWindowOperation(
    _ operation: WindowOperation,
    target: AXTarget,
    screens: [ScreenSnapshot]
  ) throws -> WindowSnapshot {
    try requireTrust()
    guard !screens.isEmpty else { throw AXFailure.cannotComplete("screen discovery") }
    if operation == .nextDesktop || operation == .previousDesktop {
      throw AXFailure.unsupported("Desktop switching through the window service")
    }
    let window = try focusedWindowElement(target: target)
    let snapshot = try snapshot(
      window: window,
      target: target,
      screens: screens,
      focusedWindow: window,
      mainWindow: nil
    )
    if operation == .restore {
      guard var stack = restoreFrames[snapshot.id], let previous = stack.popLast() else {
        throw AXFailure.cannotComplete("Restore Window because no previous frame is available")
      }
      try setFrame(window, from: snapshot.frame, to: previous, screens: screens)
      restoreFrames[snapshot.id] = stack
      return try self.snapshot(
        window: window,
        target: target,
        screens: screens,
        focusedWindow: window,
        mainWindow: nil
      )
    }

    let currentScreen = WindowGeometry.screen(containing: snapshot.frame, screens: screens)
      ?? screens[0]
    let destinationScreen: ScreenSnapshot
    if operation == .nextDisplay || operation == .previousDisplay {
      let ordered = WindowGeometry.orderedScreens(screens)
      let index = ordered.firstIndex(where: {
        $0.persistentIdentifier == currentScreen.persistentIdentifier
      }) ?? 0
      let delta = operation == .nextDisplay ? 1 : -1
      destinationScreen = ordered[(index + delta + ordered.count) % ordered.count]
    } else {
      destinationScreen = currentScreen
    }

    let destination: WindowFrame
    if operation == .nextDisplay || operation == .previousDisplay {
      let normalized = NormalizedWindowFrame.normalize(
        snapshot.frame,
        in: currentScreen.visibleFrame
      )
      destination = WindowGeometry.clamp(
        normalized.resolved(in: destinationScreen.visibleFrame),
        to: destinationScreen.visibleFrame
      )
    } else {
      guard let computed = WindowGeometry.targetFrame(
        for: operation,
        current: snapshot.frame,
        visibleFrame: destinationScreen.visibleFrame
      ) else { throw AXFailure.unsupported(operation.rawValue) }
      destination = WindowGeometry.clamp(computed, to: destinationScreen.visibleFrame)
    }
    pushRestoreFrame(snapshot.frame, for: snapshot.id)
    do {
      try setFrame(window, from: snapshot.frame, to: destination, screens: screens)
    } catch {
      _ = restoreFrames[snapshot.id]?.popLast()
      throw error
    }
    return try self.snapshot(
      window: window,
      target: target,
      screens: screens,
      focusedWindow: window,
      mainWindow: nil
    )
  }

  public func windows(targets: [AXTarget], screens: [ScreenSnapshot]) -> [WindowSnapshot] {
    guard AXIsProcessTrusted() else { return [] }
    var snapshots: [WindowSnapshot] = []
    for target in targets {
      let application = AXUIElementCreateApplication(pid_t(target.processIdentifier))
      AXUIElementSetMessagingTimeout(application, 0.75)
      let focused: AXUIElement? = attribute(
        application,
        kAXFocusedWindowAttribute,
        as: AXUIElement.self
      )
      let main: AXUIElement? = attribute(application, kAXMainWindowAttribute, as: AXUIElement.self)
      let elements: [AXUIElement] = attribute(
        application,
        kAXWindowsAttribute,
        as: [AXUIElement].self
      ) ?? []
      for window in elements where isEligible(window, screens: screens) {
        if let value = try? snapshot(
          window: window,
          target: target,
          screens: screens,
          focusedWindow: focused,
          mainWindow: main
        ) {
          snapshots.append(value)
        }
      }
    }
    return snapshots.sorted {
      if $0.isFocused != $1.isFocused { return $0.isFocused }
      if $0.isMain != $1.isMain { return $0.isMain }
      return $0.title.localizedStandardCompare($1.title) == .orderedAscending
    }
  }

  public func applyPlacements(
    _ placements: [WindowPlacement],
    screens: [ScreenSnapshot],
    fallbackScreenIdentifier: String?
  ) -> WindowArrangementReport {
    var moved = 0
    var skipped: [String] = []
    let fallback = screens.first(where: {
      $0.persistentIdentifier == fallbackScreenIdentifier
    }) ?? screens.first
    for placement in placements {
      guard placement.normalizedFrame.isValid else {
        skipped.append("A layout region is outside the usable screen bounds.")
        continue
      }
      guard let window = windowHandles[placement.windowToken] else {
        skipped.append("A matched window closed before the layout was applied.")
        continue
      }
      let screen: ScreenSnapshot?
      switch placement.screen {
      case .targetDisplay: screen = fallback
      case .persistentIdentifier(let identifier):
        screen = screens.first { $0.persistentIdentifier == identifier } ?? fallback
        if screens.allSatisfy({ $0.persistentIdentifier != identifier }) {
          skipped.append("A saved display is disconnected; its region used the target display.")
        }
      }
      guard let screen else {
        skipped.append("No display is available for a layout region.")
        continue
      }
      do {
        let currentAX = try readAXFrame(window)
        let primaryTop = try primaryDisplayTop(screens)
        let current = WindowGeometry.appKitFrame(fromAX: currentAX, primaryDisplayTop: primaryTop)
        let pid = pid(for: window)
        let identity = identity(
          for: window,
          pid: pid,
          axFrame: currentAX,
          title: attribute(window, kAXTitleAttribute, as: String.self)
        )
        pushRestoreFrame(current, for: identity)
        let destination = WindowGeometry.clamp(
          placement.normalizedFrame.resolved(in: screen.visibleFrame),
          to: screen.visibleFrame
        )
        try setFrame(window, from: current, to: destination, screens: screens)
        moved += 1
      } catch {
        skipped.append(error.localizedDescription)
      }
    }
    return WindowArrangementReport(movedWindowCount: moved, skippedReasons: Array(Set(skipped)))
  }

  public nonisolated func menuItems(
    target: AXTarget,
    showDisabled: Bool,
    populateLazyMenus: Bool = false
  ) -> AsyncThrowingStream<MenuItemSnapshot, Error> {
    AsyncThrowingStream { continuation in
      let task = Task {
        do {
          try await self.walkMenu(
            target: target,
            showDisabled: showDisabled,
            populateLazyMenus: populateLazyMenus,
            continuation: continuation
          )
          continuation.finish()
        } catch is CancellationError {
          continuation.finish()
        } catch {
          continuation.finish(throwing: error)
        }
      }
      continuation.onTermination = { _ in task.cancel() }
    }
  }

  public func pressMenuItem(sessionToken: String, targetProcessIdentifier: Int32) throws {
    try requireTrust()
    guard let element = menuHandles[sessionToken], pid(for: element) == targetProcessIdentifier else {
      throw AXFailure.staleElement
    }
    let enabled: Bool = attribute(element, kAXEnabledAttribute, as: Bool.self) ?? true
    guard enabled else { throw AXFailure.unsupported("this disabled menu item") }
    let result = AXUIElementPerformAction(element, kAXPressAction as CFString)
    guard result == .success else { throw failure(for: result, operation: "menu command") }
  }

  public func invalidateSessions(processIdentifier: Int32? = nil) {
    if processIdentifier == nil {
      menuHandles.removeAll(keepingCapacity: true)
      windowHandles.removeAll(keepingCapacity: true)
      return
    }
    menuHandles = menuHandles.filter { pid(for: $0.value) != processIdentifier }
    windowHandles = windowHandles.filter { pid(for: $0.value) != processIdentifier }
  }

  private func walkMenu(
    target: AXTarget,
    showDisabled: Bool,
    populateLazyMenus: Bool,
    continuation: AsyncThrowingStream<MenuItemSnapshot, Error>.Continuation
  ) throws {
    try requireTrust()
    let application = AXUIElementCreateApplication(pid_t(target.processIdentifier))
    AXUIElementSetMessagingTimeout(application, 0.75)
    guard let menuBar: AXUIElement = attribute(application, kAXMenuBarAttribute, as: AXUIElement.self)
    else { throw AXFailure.unsupported("menu search because this app exposes no menu bar") }
    var visited = Set<CFHashCode>()
    try walkMenuElement(
      menuBar,
      target: target,
      path: [],
      depth: 0,
      showDisabled: showDisabled,
      populateLazyMenus: populateLazyMenus,
      visited: &visited,
      continuation: continuation
    )
  }

  private func walkMenuElement(
    _ element: AXUIElement,
    target: AXTarget,
    path: [String],
    depth: Int,
    showDisabled: Bool,
    populateLazyMenus: Bool,
    visited: inout Set<CFHashCode>,
    continuation: AsyncThrowingStream<MenuItemSnapshot, Error>.Continuation
  ) throws {
    try Task.checkCancellation()
    guard depth <= 14 else { return }
    let hash = CFHash(element)
    guard visited.insert(hash).inserted else { return }
    let role: String = attribute(element, kAXRoleAttribute, as: String.self) ?? ""
    let title: String = attribute(element, kAXTitleAttribute, as: String.self) ?? ""
    let enabled: Bool = attribute(element, kAXEnabledAttribute, as: Bool.self) ?? true
    var children: [AXUIElement] = attribute(
      element,
      kAXChildrenAttribute,
      as: [AXUIElement].self
    ) ?? []
    if populateLazyMenus, role == kAXMenuBarItemRole, children.isEmpty {
      if AXUIElementPerformAction(element, kAXPressAction as CFString) == .success {
        children = attribute(element, kAXChildrenAttribute, as: [AXUIElement].self) ?? []
        postEscape()
      }
    }
    let isMenuItem = role == kAXMenuItemRole
    let childHasMenu = children.contains {
      (attribute($0, kAXRoleAttribute, as: String.self) ?? "") == kAXMenuRole
    }
    let nextPath = title.isEmpty ? path : path + [title]
    if isMenuItem, !title.isEmpty, !childHasMenu, showDisabled || enabled {
      let token = UUID().uuidString
      menuHandles[token] = element
      let item = MenuItemSnapshot(
        id: stableMenuID(target: target, path: nextPath),
        sessionToken: token,
        targetProcessIdentifier: target.processIdentifier,
        title: title,
        path: path,
        shortcut: shortcut(for: element),
        isEnabled: enabled
      )
      continuation.yield(item)
    }
    for child in children {
      try walkMenuElement(
        child,
        target: target,
        path: nextPath,
        depth: depth + 1,
        showDisabled: showDisabled,
        populateLazyMenus: populateLazyMenus,
        visited: &visited,
        continuation: continuation
      )
    }
  }

  private func focusedWindowElement(target: AXTarget) throws -> AXUIElement {
    let application = AXUIElementCreateApplication(pid_t(target.processIdentifier))
    AXUIElementSetMessagingTimeout(application, 0.75)
    let candidates: [AXUIElement?] = [
      attribute(application, kAXFocusedWindowAttribute, as: AXUIElement.self),
      attribute(application, kAXMainWindowAttribute, as: AXUIElement.self),
    ]
    if let window = candidates.compactMap({ $0 }).first { return window }
    let windows: [AXUIElement] = attribute(application, kAXWindowsAttribute, as: [AXUIElement].self)
      ?? []
    guard let window = windows.first else { throw AXFailure.noFocusedWindow }
    return window
  }

  private func snapshot(
    window: AXUIElement,
    target: AXTarget,
    screens: [ScreenSnapshot],
    focusedWindow: AXUIElement?,
    mainWindow: AXUIElement?
  ) throws -> WindowSnapshot {
    guard isEligible(window, screens: screens) else {
      throw AXFailure.unsupported("resizing this window type or full-screen window")
    }
    let axFrame = try readAXFrame(window)
    let frame = WindowGeometry.appKitFrame(
      fromAX: axFrame,
      primaryDisplayTop: try primaryDisplayTop(screens)
    )
    let processIdentifier = pid(for: window)
    let token = token(for: window, prefix: "window")
    windowHandles[token] = window
    return WindowSnapshot(
      id: identity(
        for: window,
        pid: processIdentifier,
        axFrame: axFrame,
        title: attribute(window, kAXTitleAttribute, as: String.self)
      ),
      sessionToken: token,
      target: target,
      title: attribute(window, kAXTitleAttribute, as: String.self) ?? "Untitled Window",
      frame: frame,
      screenIdentifier: WindowGeometry.screen(containing: frame, screens: screens)?
        .persistentIdentifier,
      isFocused: focusedWindow.map { CFEqual($0, window) } ?? false,
      isMain: mainWindow.map { CFEqual($0, window) } ?? false
    )
  }

  private func isEligible(_ window: AXUIElement, screens: [ScreenSnapshot]) -> Bool {
    let role: String = attribute(window, kAXRoleAttribute, as: String.self) ?? ""
    guard role == kAXWindowRole else { return false }
    let subrole: String = attribute(window, kAXSubroleAttribute, as: String.self) ?? ""
    if !subrole.isEmpty, subrole != kAXStandardWindowSubrole { return false }
    let minimized: Bool = attribute(window, kAXMinimizedAttribute, as: Bool.self) ?? false
    guard !minimized, let axFrame = try? readAXFrame(window),
      let top = try? primaryDisplayTop(screens)
    else { return false }
    let frame = WindowGeometry.appKitFrame(fromAX: axFrame, primaryDisplayTop: top)
    let appearsFullScreen = screens.contains {
      abs(frame.x - $0.frame.x) < 2 && abs(frame.y - $0.frame.y) < 2
        && abs(frame.width - $0.frame.width) < 2 && abs(frame.height - $0.frame.height) < 2
    }
    return !appearsFullScreen
  }

  private func readAXFrame(_ window: AXUIElement) throws -> WindowFrame {
    guard let positionValue: AXValue = attribute(window, kAXPositionAttribute, as: AXValue.self),
      let sizeValue: AXValue = attribute(window, kAXSizeAttribute, as: AXValue.self)
    else { throw AXFailure.unsupported("reading this window frame") }
    var position = CGPoint.zero
    var size = CGSize.zero
    guard AXValueGetValue(positionValue, .cgPoint, &position),
      AXValueGetValue(sizeValue, .cgSize, &size)
    else { throw AXFailure.cannotComplete("window frame decoding") }
    return WindowFrame(x: position.x, y: position.y, width: size.width, height: size.height)
  }

  private func setFrame(
    _ window: AXUIElement,
    from current: WindowFrame,
    to destination: WindowFrame,
    screens: [ScreenSnapshot]
  ) throws {
    var positionSettable: DarwinBoolean = false
    var sizeSettable: DarwinBoolean = false
    guard
      AXUIElementIsAttributeSettable(
        window, kAXPositionAttribute as CFString, &positionSettable) == .success,
      AXUIElementIsAttributeSettable(
        window, kAXSizeAttribute as CFString, &sizeSettable) == .success,
      positionSettable.boolValue,
      sizeSettable.boolValue
    else { throw AXFailure.unsupported("moving or resizing this window") }
    let primaryTop = try primaryDisplayTop(screens)
    let axDestination = WindowGeometry.axFrame(
      fromAppKit: destination,
      primaryDisplayTop: primaryTop
    )
    var point = CGPoint(x: axDestination.x, y: axDestination.y)
    var size = CGSize(width: axDestination.width, height: axDestination.height)
    guard let pointValue = AXValueCreate(.cgPoint, &point),
      let sizeValue = AXValueCreate(.cgSize, &size)
    else { throw AXFailure.cannotComplete("window frame encoding") }
    let shrinking = destination.width * destination.height < current.width * current.height
    if shrinking {
      try set(window, attribute: kAXSizeAttribute, value: sizeValue, operation: "window size")
      try set(window, attribute: kAXPositionAttribute, value: pointValue, operation: "window position")
    } else {
      try set(window, attribute: kAXPositionAttribute, value: pointValue, operation: "window position")
      try set(window, attribute: kAXSizeAttribute, value: sizeValue, operation: "window size")
    }
    try set(window, attribute: kAXSizeAttribute, value: sizeValue, operation: "window size")
  }

  private func set(
    _ element: AXUIElement,
    attribute: String,
    value: CFTypeRef,
    operation: String
  ) throws {
    let result = AXUIElementSetAttributeValue(element, attribute as CFString, value)
    guard result == .success else { throw failure(for: result, operation: operation) }
  }

  private func primaryDisplayTop(_ screens: [ScreenSnapshot]) throws -> Double {
    guard let primary = screens.first(where: \.isPrimary) ?? screens.first else {
      throw AXFailure.cannotComplete("screen coordinate conversion")
    }
    return primary.frame.y + primary.frame.height
  }

  private func pushRestoreFrame(_ frame: WindowFrame, for identity: WindowIdentity) {
    var stack = restoreFrames[identity, default: []]
    if stack.last != frame { stack.append(frame) }
    if stack.count > 20 { stack.removeFirst(stack.count - 20) }
    restoreFrames[identity] = stack
  }

  private func identity(
    for element: AXUIElement,
    pid: Int32,
    axFrame: WindowFrame,
    title: String?
  ) -> WindowIdentity {
    if let identifier: String = attribute(element, kAXIdentifierAttribute, as: String.self),
      !identifier.isEmpty
    {
      return WindowIdentity(processIdentifier: pid, value: "ax.\(identifier)")
    }
    if let windowNumber = cgWindowNumber(pid: pid, axFrame: axFrame, title: title) {
      return WindowIdentity(processIdentifier: pid, value: "cg.\(windowNumber)")
    }
    return WindowIdentity(processIdentifier: pid, value: "cf.\(CFHash(element))")
  }

  private func cgWindowNumber(pid: Int32, axFrame: WindowFrame, title: String?) -> UInt32? {
    guard let records = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID)
      as? [[String: Any]]
    else { return nil }
    let candidates = records.compactMap { record -> (number: UInt32, score: Double)? in
      guard (record[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value == pid,
        (record[kCGWindowLayer as String] as? NSNumber)?.intValue == 0,
        let number = (record[kCGWindowNumber as String] as? NSNumber)?.uint32Value,
        let boundsValue = record[kCGWindowBounds as String]
      else { return nil }
      let boundsReference = boundsValue as CFTypeRef
      guard CFGetTypeID(boundsReference) == CFDictionaryGetTypeID(),
        let bounds = CGRect(dictionaryRepresentation: boundsValue as! CFDictionary)
      else { return nil }
      let frameScore = abs(bounds.minX - axFrame.x) + abs(bounds.minY - axFrame.y)
        + abs(bounds.width - axFrame.width) + abs(bounds.height - axFrame.height)
      guard frameScore < 16 else { return nil }
      let listedTitle = record[kCGWindowName as String] as? String
      let titlePenalty = title?.isEmpty == false && listedTitle?.isEmpty == false && title != listedTitle
        ? 8.0 : 0
      return (number, frameScore + titlePenalty)
    }
    return candidates.min(by: { $0.score < $1.score })?.number
  }

  private func token(for element: AXUIElement, prefix: String) -> String {
    "\(prefix).\(pid(for: element)).\(CFHash(element))"
  }

  private func pid(for element: AXUIElement) -> Int32 {
    var processIdentifier: pid_t = 0
    AXUIElementGetPid(element, &processIdentifier)
    return Int32(processIdentifier)
  }

  private func shortcut(for element: AXUIElement) -> String? {
    let character: String? = attribute(element, kAXMenuItemCmdCharAttribute, as: String.self)
    guard let character, !character.isEmpty else { return nil }
    let modifiers: Int = attribute(element, kAXMenuItemCmdModifiersAttribute, as: Int.self) ?? 0
    var output = ""
    if modifiers & (1 << 2) != 0 { output += "⌃" }
    if modifiers & (1 << 1) != 0 { output += "⌥" }
    if modifiers & (1 << 0) != 0 { output += "⇧" }
    if modifiers & (1 << 3) == 0 { output += "⌘" }
    return output + character.uppercased()
  }

  private func stableMenuID(target: AXTarget, path: [String]) -> String {
    let value = "\(target.bundleIdentifier ?? String(target.processIdentifier))|\(path.joined(separator: ">"))"
    var hash: UInt64 = 14_695_981_039_346_656_037
    for byte in value.utf8 {
      hash ^= UInt64(byte)
      hash &*= 1_099_511_628_211
    }
    return "menu.\(String(hash, radix: 16))"
  }

  private func postEscape() {
    guard let source = CGEventSource(stateID: .combinedSessionState),
      let down = CGEvent(keyboardEventSource: source, virtualKey: 53, keyDown: true),
      let up = CGEvent(keyboardEventSource: source, virtualKey: 53, keyDown: false)
    else { return }
    down.post(tap: .cghidEventTap)
    up.post(tap: .cghidEventTap)
  }

  private func requireTrust() throws {
    guard AXIsProcessTrusted() else { throw AXFailure.permissionRequired }
  }

  private func failure(for error: AXError, operation: String) -> AXFailure {
    switch error {
    case .apiDisabled: .permissionRequired
    case .invalidUIElement, .invalidUIElementObserver: .staleElement
    case .attributeUnsupported, .actionUnsupported, .notImplemented: .unsupported(operation)
    case .cannotComplete: .timedOut
    default: .cannotComplete(operation)
    }
  }

  private func attribute<T>(_ element: AXUIElement, _ name: String, as type: T.Type) -> T? {
    var value: CFTypeRef?
    guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success,
      let value
    else { return nil }
    return value as? T
  }
}
