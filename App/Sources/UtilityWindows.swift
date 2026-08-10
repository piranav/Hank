@preconcurrency import AppKit
import HankStore
import QuartzCore
import SwiftUI
@preconcurrency import Translation
import UserNotifications

@MainActor
final class UtilityTimerController: NSObject {
  private let repository: GRDBUsageRepository
  private let activityChanged: @MainActor (String?) -> Void
  private var active: [UUID: ScheduledUtilityTimer] = [:]
  private var ticker: Timer?

  init(
    repository: GRDBUsageRepository,
    activityChanged: @escaping @MainActor (String?) -> Void
  ) {
    self.repository = repository
    self.activityChanged = activityChanged
  }

  func restore() async {
    let timers = (try? await repository.activeScheduledTimers()) ?? []
    let now = Date()
    for timer in timers where timer.fireAt > now { active[timer.id] = timer }
    for timer in timers where timer.fireAt <= now {
      try? await repository.finishScheduledTimer(id: timer.id, firedAt: timer.fireAt)
    }
    updateTicker()
  }

  func createTimer() async throws {
    let alert = NSAlert()
    alert.messageText = "Start Timer"
    alert.informativeText = "Timers persist if Hank relaunches. Notification access is requested only when you create one."
    let stack = NSStackView()
    stack.orientation = .vertical
    stack.spacing = 8
    let title = NSTextField(string: "Timer")
    title.placeholderString = "Timer name"
    let minutes = NSTextField(string: "15")
    minutes.placeholderString = "Minutes"
    stack.addArrangedSubview(title)
    stack.addArrangedSubview(minutes)
    stack.frame = NSRect(x: 0, y: 0, width: 300, height: 56)
    alert.accessoryView = stack
    alert.addButton(withTitle: "Start")
    if !active.isEmpty { alert.addButton(withTitle: "Cancel Soonest") }
    alert.addButton(withTitle: "Cancel")
    let response = alert.runModal()
    if response == .alertSecondButtonReturn, let soonest = active.values.min(by: { $0.fireAt < $1.fireAt }) {
      try await cancel(soonest)
      return
    }
    guard response == .alertFirstButtonReturn, let value = Double(minutes.stringValue), value > 0
    else { return }
    try await schedule(
      ScheduledUtilityTimer(
        kind: .timer,
        title: title.stringValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
          ? "Timer" : title.stringValue,
        fireAt: Date().addingTimeInterval(value * 60)
      ))
  }

  func createAlarm() async throws {
    let alert = NSAlert()
    alert.messageText = "Create Alarm"
    alert.informativeText = "Choose a time. If it has passed today, Hank schedules tomorrow."
    let stack = NSStackView()
    stack.orientation = .vertical
    stack.spacing = 8
    let title = NSTextField(string: "Alarm")
    let picker = NSDatePicker()
    picker.datePickerElements = [.hourMinute]
    picker.datePickerStyle = .textFieldAndStepper
    picker.dateValue = Date().addingTimeInterval(3_600)
    stack.addArrangedSubview(title)
    stack.addArrangedSubview(picker)
    stack.frame = NSRect(x: 0, y: 0, width: 300, height: 58)
    alert.accessoryView = stack
    alert.addButton(withTitle: "Schedule")
    alert.addButton(withTitle: "Cancel")
    guard alert.runModal() == .alertFirstButtonReturn else { return }
    let calendar = Calendar.current
    let components = calendar.dateComponents([.hour, .minute], from: picker.dateValue)
    var fireAt = calendar.nextDate(
      after: Date(), matching: components, matchingPolicy: .nextTimePreservingSmallerComponents)
      ?? Date().addingTimeInterval(3_600)
    if fireAt.timeIntervalSinceNow < 1 { fireAt = fireAt.addingTimeInterval(86_400) }
    try await schedule(
      ScheduledUtilityTimer(
        kind: .alarm,
        title: title.stringValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
          ? "Alarm" : title.stringValue,
        fireAt: fireAt
      ))
  }

  private func schedule(_ timer: ScheduledUtilityTimer) async throws {
    let center = UNUserNotificationCenter.current()
    let granted = try await center.requestAuthorization(options: [.alert, .sound])
    guard granted else {
      throw NSError(
        domain: "Hank.Timer", code: 1,
        userInfo: [NSLocalizedDescriptionKey: "Enable Hank notifications in System Settings to create timers and alarms."])
    }
    try await repository.saveScheduledTimer(timer)
    let content = UNMutableNotificationContent()
    content.title = timer.kind == .timer ? "Hank Timer" : "Hank Alarm"
    content.body = timer.title
    content.sound = .default
    let trigger = UNTimeIntervalNotificationTrigger(
      timeInterval: max(1, timer.fireAt.timeIntervalSinceNow), repeats: false)
    try await center.add(
      UNNotificationRequest(identifier: timer.id.uuidString, content: content, trigger: trigger))
    active[timer.id] = timer
    updateTicker()
  }

  private func cancel(_ timer: ScheduledUtilityTimer) async throws {
    UNUserNotificationCenter.current().removePendingNotificationRequests(
      withIdentifiers: [timer.id.uuidString])
    try await repository.cancelScheduledTimer(id: timer.id)
    active[timer.id] = nil
    updateTicker()
  }

  private func updateTicker() {
    ticker?.invalidate()
    ticker = nil
    tick()
    guard !active.isEmpty else { return }
    ticker = Timer.scheduledTimer(
      timeInterval: 1,
      target: self,
      selector: #selector(tick),
      userInfo: nil,
      repeats: true
    )
    RunLoop.main.add(ticker!, forMode: .common)
  }

  @objc private func tick() {
    let now = Date()
    let expired = active.values.filter { $0.fireAt <= now }
    for timer in expired {
      active[timer.id] = nil
      Task { try? await repository.finishScheduledTimer(id: timer.id) }
    }
    guard let soonest = active.values.min(by: { $0.fireAt < $1.fireAt }) else {
      ticker?.invalidate()
      ticker = nil
      activityChanged(expired.last.map { "\($0.title) finished" })
      return
    }
    let remaining = max(0, Int(soonest.fireAt.timeIntervalSinceNow.rounded(.up)))
    activityChanged("\(soonest.title) · \(String(format: "%02d:%02d", remaining / 60, remaining % 60))")
  }
}

@MainActor
final class ScratchpadWindowController: NSWindowController, NSWindowDelegate, NSTextViewDelegate {
  private let repository: GRDBUsageRepository
  private let textView = NSTextView()
  private var saveTask: Task<Void, Never>?
  private var loaded = false

  init(repository: GRDBUsageRepository) {
    self.repository = repository
    let scroll = NSScrollView()
    scroll.documentView = textView
    scroll.hasVerticalScroller = true
    scroll.drawsBackground = false
    textView.isRichText = false
    textView.allowsUndo = true
    textView.font = .monospacedSystemFont(ofSize: 14, weight: .regular)
    textView.textContainerInset = NSSize(width: 18, height: 18)
    textView.setAccessibilityLabel("Markdown scratchpad")
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 680, height: 520), styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
    window.title = "Hank Scratchpad — Markdown"
    window.contentView = scroll
    window.isReleasedWhenClosed = false
    window.center()
    super.init(window: window)
    window.delegate = self
    textView.delegate = self
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError() }

  func show() {
    NSApp.activate()
    showWindow(nil)
    window?.makeKeyAndOrderFront(nil)
    guard !loaded else { return }
    loaded = true
    Task { [weak self] in
      guard let self else { return }
      self.textView.string = (try? await self.repository.scratchpadMarkdown()) ?? ""
    }
  }

  func textDidChange(_ notification: Notification) {
    saveTask?.cancel()
    let markdown = textView.string
    saveTask = Task { [weak self] in
      try? await Task.sleep(for: .milliseconds(350))
      guard !Task.isCancelled else { return }
      try? await self?.repository.saveScratchpadMarkdown(markdown)
    }
  }

  func windowWillClose(_ notification: Notification) {
    saveTask?.cancel()
    let markdown = textView.string
    Task { [repository] in try? await repository.saveScratchpadMarkdown(markdown) }
  }
}

@MainActor
final class TypingPracticeWindowController: NSWindowController, NSTextViewDelegate {
  private let repository: GRDBUsageRepository
  private let sample = "Hank keeps useful tools close, fast, private, and ready whenever the work begins."
  private let input = NSTextView()
  private let status = NSTextField(labelWithString: "Start typing to begin.")
  private var startedAt: Date?

  init(repository: GRDBUsageRepository) {
    self.repository = repository
    let sampleLabel = NSTextField(wrappingLabelWithString: sample)
    sampleLabel.font = .systemFont(ofSize: 18, weight: .medium)
    let scroll = NSScrollView()
    scroll.documentView = input
    scroll.hasVerticalScroller = true
    input.isRichText = false
    input.font = .systemFont(ofSize: 17)
    input.textContainerInset = NSSize(width: 10, height: 10)
    let reset = NSButton(title: "Reset", target: nil, action: nil)
    let stack = NSStackView(views: [sampleLabel, scroll, status, reset])
    stack.orientation = .vertical
    stack.alignment = .leading
    stack.spacing = 14
    stack.edgeInsets = NSEdgeInsets(top: 22, left: 22, bottom: 22, right: 22)
    scroll.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -44).isActive = true
    scroll.heightAnchor.constraint(equalToConstant: 150).isActive = true
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 650, height: 350), styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
    window.title = "Hank Typing Practice"
    window.contentView = stack
    window.isReleasedWhenClosed = false
    window.center()
    super.init(window: window)
    reset.target = self
    reset.action = #selector(resetPractice)
    input.delegate = self
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError() }

  func show() {
    resetPractice()
    NSApp.activate()
    showWindow(nil)
    window?.makeKeyAndOrderFront(nil)
    window?.makeFirstResponder(input)
  }

  func textDidChange(_ notification: Notification) {
    if startedAt == nil { startedAt = Date() }
    guard let startedAt else { return }
    let typed = input.string
    let seconds = max(1, Date().timeIntervalSince(startedAt))
    let correct = zip(typed, sample).filter { $0 == $1 }.count
    let accuracy = typed.isEmpty ? 1 : Double(correct) / Double(typed.count)
    let words = Double(typed.count) / 5
    let wpm = words / (seconds / 60)
    status.stringValue = String(format: "%.0f WPM · %.1f%% accuracy", wpm, accuracy * 100)
    if typed.count >= sample.count {
      input.isEditable = false
      Task {
        try? await repository.saveTypingResult(
          TypingPracticeResult(wordsPerMinute: wpm, accuracy: accuracy, duration: seconds))
      }
    }
  }

  @objc private func resetPractice() {
    input.string = ""
    input.isEditable = true
    startedAt = nil
    status.stringValue = "Start typing to begin."
  }
}

@MainActor
final class TranslationWindowController: NSWindowController {
  init() {
    let host = NSHostingController(rootView: TranslationWorkspace())
    let window = NSWindow(contentViewController: host)
    window.title = "Hank Translation"
    window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
    window.setContentSize(NSSize(width: 720, height: 480))
    window.minSize = NSSize(width: 560, height: 380)
    window.isReleasedWhenClosed = false
    window.center()
    super.init(window: window)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError() }

  func show() {
    NSApp.activate()
    showWindow(nil)
    window?.makeKeyAndOrderFront(nil)
  }
}

private struct TranslationWorkspace: View {
  private struct Language: Identifiable {
    let id: String
    let name: String
  }

  private let languages = [
    Language(id: "en", name: "English"), Language(id: "es", name: "Spanish"),
    Language(id: "fr", name: "French"), Language(id: "de", name: "German"),
    Language(id: "it", name: "Italian"), Language(id: "pt", name: "Portuguese"),
    Language(id: "ja", name: "Japanese"), Language(id: "ko", name: "Korean"),
    Language(id: "zh-Hans", name: "Chinese (Simplified)"),
  ]
  @State private var source = ""
  @State private var result = ""
  @State private var target = "es"
  @State private var configuration: TranslationSession.Configuration?
  @State private var isTranslating = false
  @State private var status = "Runs on device after Apple's language pack is installed."

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack {
        Text("Detect Language").font(.headline)
        Image(systemName: "arrow.right")
        Picker("Target", selection: $target) {
          ForEach(languages) { language in Text(language.name).tag(language.id) }
        }
        .frame(width: 220)
        Spacer()
        if isTranslating { ProgressView().controlSize(.small) }
      }
      HSplitView {
        TextEditor(text: $source)
          .font(.body)
          .overlay(RoundedRectangle(cornerRadius: 7).stroke(.quaternary))
        ScrollView {
          Text(result.isEmpty ? "Translation appears here." : result)
            .foregroundStyle(result.isEmpty ? .secondary : .primary)
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .padding(10)
        }
        .overlay(RoundedRectangle(cornerRadius: 7).stroke(.quaternary))
      }
      Text(status).font(.caption).foregroundStyle(.secondary)
      HStack {
        Button("Copy Result") {
          NSPasteboard.general.clearContents()
          NSPasteboard.general.setString(result, forType: .string)
        }
        .disabled(result.isEmpty)
        Spacer()
        Button("Translate") {
          guard !source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
          isTranslating = true
          status = "Preparing on-device translation…"
          configuration = TranslationSession.Configuration(
            source: nil,
            target: Locale.Language(identifier: target)
          )
        }
        .buttonStyle(.borderedProminent)
        .keyboardShortcut(.return, modifiers: .command)
        .disabled(isTranslating || source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
      }
    }
    .padding(18)
    .translationTask(configuration) { session in
      do {
        try await session.prepareTranslation()
        let response = try await session.translate(source)
        result = response.targetText
        status = "Translated on device."
      } catch {
        status = error.localizedDescription
      }
      isTranslating = false
      configuration = nil
    }
  }
}

@MainActor
enum ConfettiOverlay {
  private static var windows: [NSWindow] = []

  static func show() {
    let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    windows = NSScreen.screens.map { screen in
      let window = NSWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
      window.level = .screenSaver
      window.backgroundColor = .clear
      window.isOpaque = false
      window.ignoresMouseEvents = true
      window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
      window.contentView = ConfettiView(frame: screen.frame, reduceMotion: reduceMotion)
      window.orderFrontRegardless()
      return window
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + (reduceMotion ? 1.0 : 3.0)) {
      windows.forEach { $0.orderOut(nil) }
      windows.removeAll()
    }
  }
}

private final class ConfettiView: NSView {
  init(frame: NSRect, reduceMotion: Bool) {
    super.init(frame: frame)
    wantsLayer = true
    if reduceMotion {
      let text = CATextLayer()
      text.string = "🎉"
      text.fontSize = 56
      text.alignmentMode = .center
      text.frame = CGRect(x: frame.midX - 50, y: frame.midY - 40, width: 100, height: 80)
      layer?.addSublayer(text)
      return
    }
    let emitter = CAEmitterLayer()
    emitter.emitterPosition = CGPoint(x: frame.midX, y: frame.maxY + 20)
    emitter.emitterShape = .line
    emitter.emitterSize = CGSize(width: frame.width, height: 1)
    let colors: [NSColor] = [.systemOrange, .systemYellow, .systemPink, .systemTeal, .white]
    emitter.emitterCells = colors.map { color in
      let cell = CAEmitterCell()
      cell.birthRate = 6
      cell.lifetime = 5
      cell.velocity = 180
      cell.velocityRange = 90
      cell.emissionLongitude = -.pi / 2
      cell.emissionRange = .pi / 5
      cell.spinRange = 5
      cell.scale = 0.6
      cell.scaleRange = 0.3
      cell.contents = Self.particle(color: color)
      return cell
    }
    layer?.addSublayer(emitter)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError() }

  private static func particle(color: NSColor) -> CGImage? {
    let image = NSImage(size: NSSize(width: 12, height: 7))
    image.lockFocus()
    color.setFill()
    NSBezierPath(roundedRect: NSRect(x: 0, y: 0, width: 12, height: 7), xRadius: 2, yRadius: 2).fill()
    image.unlockFocus()
    return image.cgImage(forProposedRect: nil, context: nil, hints: nil)
  }
}
