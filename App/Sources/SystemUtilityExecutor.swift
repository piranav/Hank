@preconcurrency import AVFoundation
@preconcurrency import AppKit
@preconcurrency import CoreAudio
@preconcurrency import CoreWLAN
import Darwin
import HankBuiltins
import HankKernel
import HankPermissions
@preconcurrency import IOBluetooth
import IOKit.pwr_mgt
@preconcurrency import ScreenCaptureKit
@preconcurrency import Speech

@MainActor
final class SystemUtilityExecutor: CommandExecutor {
  private let permissionCenter: PermissionCenter
  private let picturesDirectory: URL
  private let moviesDirectory: URL
  private let audioDirectory: URL
  private let caffeinate = CaffeinateService()
  private let audioRecorder = AudioRecordingService()
  private let screenRecorder: ScreenRecordingService
  private let activityChanged: @MainActor (String?) -> Void

  init(
    permissionCenter: PermissionCenter,
    picturesDirectory: URL,
    moviesDirectory: URL,
    audioDirectory: URL,
    activityChanged: @escaping @MainActor (String?) -> Void
  ) {
    self.permissionCenter = permissionCenter
    self.picturesDirectory = picturesDirectory
    self.moviesDirectory = moviesDirectory
    self.audioDirectory = audioDirectory
    self.activityChanged = activityChanged
    screenRecorder = ScreenRecordingService(
      destinationDirectory: moviesDirectory,
      activityChanged: activityChanged
    )
  }

  func execute(
    action: CommandActionDescriptor,
    for command: CommandDescriptor
  ) async throws -> CommandExecutionResult {
    guard case .utility(let metadata) = command.kind else {
      throw CommandExecutionError.unsupportedAction(action.id)
    }
    if action.id == SystemUtilityActionID.stopAndTranscribe {
      try await stopAndTranscribeAudio()
      return .dismiss
    }
    if action.id == SystemUtilityActionID.terminateProcess
      || action.id == SystemUtilityActionID.forceTerminateProcess
    {
      return try executeProcess(action: action, metadata: metadata, title: command.title)
    }
    if metadata.identifier == "audio-volume" {
      return try executeVolume(action: action, metadata: metadata)
    }
    switch metadata.identifier {
    case "sleep":
      guard confirm("Sleep this Mac?", destructive: false) else { return .keepOpen }
      try runAppleScript("tell application \"System Events\" to sleep")
    case "restart":
      guard confirm("Restart this Mac?", destructive: true) else { return .keepOpen }
      try runAppleScript("tell application \"System Events\" to restart")
    case "shutdown":
      guard confirm("Shut down this Mac?", destructive: true) else { return .keepOpen }
      try runAppleScript("tell application \"System Events\" to shut down")
    case "logout":
      guard confirm("Log out now?", destructive: true) else { return .keepOpen }
      try runAppleScript("tell application \"System Events\" to log out")
    case "display-sleep":
      try runProcess("/usr/bin/pmset", arguments: ["displaysleepnow"])
    case "empty-trash":
      guard confirm("Empty the Trash? This cannot be undone.", destructive: true) else {
        return .keepOpen
      }
      try runAppleScript("tell application \"Finder\" to empty trash")
    case "wifi-toggle":
      try toggleWiFi()
    case "dark-mode-toggle":
      try runAppleScript(
        "tell application \"System Events\" to tell appearance preferences to set dark mode to not dark mode"
      )
    case "hidden-files-toggle":
      try toggleHiddenFiles()
    case "flush-dns-copy":
      copy("sudo dscacheutil -flushcache; sudo killall -HUP mDNSResponder")
    case "screenshot":
      try captureScreenshot()
    case "screen-recording":
      try await screenRecorder.toggle()
    case "audio-recording":
      try await toggleAudioRecording()
    case "caffeinate":
      startOrStopCaffeinate(action: action, metadata: metadata)
    case "bluetooth-connect", "bluetooth-disconnect":
      try setBluetooth(metadata)
    case "audio-output", "audio-input":
      try setDefaultAudioDevice(metadata)
    case "display-resolution":
      try setDisplayResolution(metadata)
    case "shortcut-run":
      guard let name = metadata.argument else { throw missingArgument() }
      try runProcess("/usr/bin/shortcuts", arguments: ["run", name])
    case "volume-eject":
      guard let path = metadata.argument else { throw missingArgument() }
      try NSWorkspace.shared.unmountAndEjectDevice(at: URL(filePath: path))
    case "monitor":
      return .keepOpen
    default:
      throw CommandExecutionError.unsupportedAction(action.id)
    }
    return .dismiss
  }

  private func executeProcess(
    action: CommandActionDescriptor,
    metadata: UtilityMetadata,
    title: String
  ) throws -> CommandExecutionResult {
    guard let value = metadata.argument, let pid = Int32(value), pid > 1 else {
      throw missingArgument()
    }
    if action.id == SystemUtilityActionID.forceTerminateProcess {
      guard confirm("Force quit \(title)? Unsaved changes will be lost.", destructive: true) else {
        return .keepOpen
      }
      guard Darwin.kill(pid, SIGKILL) == 0 else { throw processTerminationError() }
    } else {
      guard Darwin.kill(pid, SIGTERM) == 0 else { throw processTerminationError() }
    }
    return .refresh
  }

  private func executeVolume(
    action: CommandActionDescriptor,
    metadata: UtilityMetadata
  ) throws -> CommandExecutionResult {
    let suffix =
      action.id.rawValue.split(separator: ":").last.map(String.init)
      ?? metadata.argument ?? "50"
    if suffix == "mute" {
      var address = AudioObjectPropertyAddress(
        mSelector: kAudioDevicePropertyMute,
        mScope: kAudioDevicePropertyScopeOutput,
        mElement: kAudioObjectPropertyElementMain
      )
      let device = try defaultAudioDevice(selector: kAudioHardwarePropertyDefaultOutputDevice)
      var muted: UInt32 = 0
      var size = UInt32(MemoryLayout<UInt32>.size)
      _ = AudioObjectGetPropertyData(device, &address, 0, nil, &size, &muted)
      muted = muted == 0 ? 1 : 0
      let status = AudioObjectSetPropertyData(device, &address, 0, nil, size, &muted)
      guard status == noErr else { throw osStatusError("mute", status) }
    } else {
      let percentage = Float(suffix) ?? 50
      let device = try defaultAudioDevice(selector: kAudioHardwarePropertyDefaultOutputDevice)
      var address = AudioObjectPropertyAddress(
        mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
        mScope: kAudioDevicePropertyScopeOutput,
        mElement: kAudioObjectPropertyElementMain
      )
      var scalar = min(max(percentage / 100, 0), 1)
      let size = UInt32(MemoryLayout<Float32>.size)
      let status = AudioObjectSetPropertyData(device, &address, 0, nil, size, &scalar)
      guard status == noErr else { throw osStatusError("volume", status) }
    }
    return .dismiss
  }

  private func toggleWiFi() throws {
    guard let interface = CWWiFiClient.shared().interface() else {
      throw CommandExecutionError.actionFailed("No Wi-Fi interface is available.")
    }
    do {
      try interface.setPower(!interface.powerOn())
    } catch {
      throw CommandExecutionError.actionFailed(
        "Wi-Fi power could not be changed. macOS may require administrator approval: \(error.localizedDescription)"
      )
    }
  }

  private func toggleHiddenFiles() throws {
    let current = try processOutput(
      "/usr/bin/defaults",
      arguments: ["read", "com.apple.finder", "AppleShowAllFiles"]
    ).trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    let enabled = current == "1" || current == "true" || current == "yes"
    try runProcess(
      "/usr/bin/defaults",
      arguments: [
        "write", "com.apple.finder", "AppleShowAllFiles", "-bool", enabled ? "false" : "true",
      ]
    )
    try runProcess("/usr/bin/killall", arguments: ["Finder"])
  }

  private func captureScreenshot() throws {
    try FileManager.default.createDirectory(
      at: picturesDirectory, withIntermediateDirectories: true)
    let destination = picturesDirectory.appending(path: "Hank Screenshot \(timestamp()).png")
    try runProcess("/usr/sbin/screencapture", arguments: ["-i", destination.path])
  }

  private func toggleAudioRecording() async throws {
    if audioRecorder.isRecording {
      _ = try audioRecorder.stop()
      activityChanged(nil)
      return
    }
    let status = await permissionCenter.request(.microphone)
    guard status == .authorized else {
      if let url = PermissionCenter.settingsURL(for: .microphone) { NSWorkspace.shared.open(url) }
      throw CommandExecutionError.actionFailed("Microphone permission is required to record audio.")
    }
    try FileManager.default.createDirectory(at: audioDirectory, withIntermediateDirectories: true)
    let destination = audioDirectory.appending(path: "Hank Audio \(timestamp()).caf")
    try audioRecorder.start(destination: destination)
    activityChanged("Recording audio")
  }

  private func stopAndTranscribeAudio() async throws {
    guard audioRecorder.isRecording else {
      throw CommandExecutionError.actionFailed(
        "Start an audio recording before choosing Stop and Transcribe."
      )
    }
    guard let recordingURL = try audioRecorder.stop() else {
      throw CommandExecutionError.actionFailed("The audio recording file is unavailable.")
    }
    activityChanged(nil)
    let status = await permissionCenter.request(.speechRecognition)
    guard status == .authorized else {
      if let url = PermissionCenter.settingsURL(for: .speechRecognition) {
        NSWorkspace.shared.open(url)
      }
      throw CommandExecutionError.actionFailed(
        "Speech Recognition permission is required to transcribe this recording."
      )
    }
    guard let recognizer = SFSpeechRecognizer(locale: Locale.current),
      recognizer.supportsOnDeviceRecognition
    else {
      throw CommandExecutionError.actionFailed(
        "On-device speech recognition is unavailable for the current language. The recording was saved."
      )
    }
    let request = SFSpeechURLRecognitionRequest(url: recordingURL)
    request.requiresOnDeviceRecognition = true
    request.shouldReportPartialResults = false
    let transcript = try await withCheckedThrowingContinuation {
      (continuation: CheckedContinuation<String, Error>) in
      let completion = SpeechRecognitionCompletion(continuation)
      recognizer.recognitionTask(with: request) { result, error in
        if let error {
          completion.resume(throwing: error)
        } else if let result, result.isFinal {
          completion.resume(returning: result.bestTranscription.formattedString)
        }
      }
    }
    let transcriptURL = recordingURL.deletingPathExtension().appendingPathExtension("txt")
    try transcript.write(to: transcriptURL, atomically: true, encoding: .utf8)
    NSWorkspace.shared.activateFileViewerSelecting([transcriptURL])
  }

  private func startOrStopCaffeinate(
    action: CommandActionDescriptor,
    metadata: UtilityMetadata
  ) {
    let value = action.id.rawValue.split(separator: ":").last.map(String.init)
      ?? metadata.argument ?? "900"
    if value == "cancel" {
      caffeinate.stop()
      activityChanged(nil)
      return
    }
    let duration: TimeInterval?
    if value == "custom" {
      duration = requestCaffeinateDuration()
      guard duration != nil else { return }
    } else if value == "indefinite" {
      duration = nil
    } else {
      duration = TimeInterval(value) ?? 900
    }
    caffeinate.start(duration: duration) { [weak self] message in
      self?.activityChanged(message)
    }
  }

  private func setBluetooth(_ metadata: UtilityMetadata) throws {
    guard let address = metadata.argument, let device = IOBluetoothDevice(addressString: address)
    else { throw missingArgument() }
    let result =
      metadata.identifier == "bluetooth-connect"
      ? device.openConnection() : device.closeConnection()
    guard result == kIOReturnSuccess else {
      throw CommandExecutionError.actionFailed("Bluetooth operation failed (IOReturn \(result)).")
    }
  }

  private func setDefaultAudioDevice(_ metadata: UtilityMetadata) throws {
    guard let raw = metadata.argument, let deviceID = AudioDeviceID(raw) else {
      throw missingArgument()
    }
    var device = deviceID
    var address = AudioObjectPropertyAddress(
      mSelector: metadata.identifier == "audio-input"
        ? kAudioHardwarePropertyDefaultInputDevice : kAudioHardwarePropertyDefaultOutputDevice,
      mScope: kAudioObjectPropertyScopeGlobal,
      mElement: kAudioObjectPropertyElementMain
    )
    let status = AudioObjectSetPropertyData(
      AudioObjectID(kAudioObjectSystemObject),
      &address,
      0,
      nil,
      UInt32(MemoryLayout<AudioDeviceID>.size),
      &device
    )
    guard status == noErr else { throw osStatusError("audio device", status) }
  }

  private func setDisplayResolution(_ metadata: UtilityMetadata) throws {
    guard let argument = metadata.argument else { throw missingArgument() }
    let parts = argument.split(separator: "|")
    guard parts.count == 5, let displayID = CGDirectDisplayID(parts[0]),
      let modeID = Int32(parts[4]),
      let previousMode = CGDisplayCopyDisplayMode(displayID),
      let modes = CGDisplayCopyAllDisplayModes(displayID, nil) as? [CGDisplayMode],
      let selectedMode = modes.first(where: { $0.ioDisplayModeID == modeID })
    else { throw CommandExecutionError.actionFailed("The selected display mode is unavailable.") }
    let status = CGDisplaySetDisplayMode(displayID, selectedMode, nil)
    guard status == .success else {
      throw CommandExecutionError.actionFailed(
        "macOS rejected the display mode (\(status.rawValue)).")
    }

    var kept = false
    let rollback = DispatchWorkItem {
      guard !kept else { return }
      CGDisplaySetDisplayMode(displayID, previousMode, nil)
      NSApp.abortModal()
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + 15, execute: rollback)
    let alert = NSAlert()
    alert.messageText = "Keep this display resolution?"
    alert.informativeText =
      "Hank will restore the previous resolution automatically after 15 seconds."
    alert.addButton(withTitle: "Keep")
    alert.addButton(withTitle: "Revert")
    kept = alert.runModal() == .alertFirstButtonReturn
    rollback.cancel()
    if !kept { CGDisplaySetDisplayMode(displayID, previousMode, nil) }
  }

  private func defaultAudioDevice(selector: AudioObjectPropertySelector) throws -> AudioDeviceID {
    var address = AudioObjectPropertyAddress(
      mSelector: selector,
      mScope: kAudioObjectPropertyScopeGlobal,
      mElement: kAudioObjectPropertyElementMain
    )
    var device = AudioDeviceID(0)
    var size = UInt32(MemoryLayout<AudioDeviceID>.size)
    let status = AudioObjectGetPropertyData(
      AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device)
    guard status == noErr else { throw osStatusError("default audio device", status) }
    return device
  }

  private func runAppleScript(_ source: String) throws {
    var error: NSDictionary?
    guard NSAppleScript(source: source)?.executeAndReturnError(&error) != nil else {
      let message = error?[NSAppleScript.errorMessage] as? String ?? "Apple Event failed."
      throw CommandExecutionError.actionFailed(message)
    }
  }

  private func runProcess(_ executable: String, arguments: [String]) throws {
    _ = try processOutput(executable, arguments: arguments)
  }

  private func processOutput(_ executable: String, arguments: [String]) throws -> String {
    let process = Process()
    let output = Pipe()
    let errors = Pipe()
    process.executableURL = URL(filePath: executable)
    process.arguments = arguments
    process.standardOutput = output
    process.standardError = errors
    try process.run()
    process.waitUntilExit()
    guard process.terminationStatus == 0 else {
      let message = String(
        decoding: errors.fileHandleForReading.readDataToEndOfFile(),
        as: UTF8.self
      )
      throw CommandExecutionError.actionFailed(
        message.isEmpty ? "\(URL(filePath: executable).lastPathComponent) failed." : message
      )
    }
    return String(
      decoding: output.fileHandleForReading.readDataToEndOfFile(),
      as: UTF8.self
    )
  }

  private func confirm(_ message: String, destructive: Bool) -> Bool {
    let alert = NSAlert()
    alert.alertStyle = destructive ? .critical : .warning
    alert.messageText = message
    alert.addButton(withTitle: destructive ? "Continue" : "OK")
    alert.addButton(withTitle: "Cancel")
    return alert.runModal() == .alertFirstButtonReturn
  }

  private func copy(_ value: String) {
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(value, forType: .string)
  }

  private func timestamp() -> String {
    let formatter = DateFormatter()
    formatter.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
    return formatter.string(from: Date())
  }

  private func missingArgument() -> CommandExecutionError {
    .actionFailed("The utility command is missing required data.")
  }

  private func osStatusError(_ operation: String, _ status: OSStatus) -> CommandExecutionError {
    .actionFailed("Could not change \(operation) (OSStatus \(status)).")
  }

  private func processTerminationError() -> CommandExecutionError {
    let message = String(cString: strerror(errno))
    return .actionFailed("macOS did not permit process termination: \(message)")
  }

  private func requestCaffeinateDuration() -> TimeInterval? {
    let alert = NSAlert()
    alert.messageText = "Custom Caffeinate Duration"
    alert.informativeText = "Enter a number of minutes."
    let field = NSTextField(string: "90")
    field.frame = NSRect(x: 0, y: 0, width: 220, height: 24)
    alert.accessoryView = field
    alert.addButton(withTitle: "Start")
    alert.addButton(withTitle: "Cancel")
    guard alert.runModal() == .alertFirstButtonReturn,
      let minutes = Double(field.stringValue), minutes > 0
    else { return nil }
    return min(minutes, 43_200) * 60
  }
}

@MainActor
private final class CaffeinateService {
  private var assertionID = IOPMAssertionID(0)
  private var timer: Timer?
  private var endsAt: Date?
  var isActive: Bool { assertionID != 0 }

  func start(duration: TimeInterval?, onUpdate: @escaping @MainActor (String?) -> Void) {
    stop()
    IOPMAssertionCreateWithName(
      kIOPMAssertionTypePreventUserIdleSystemSleep as CFString,
      IOPMAssertionLevel(kIOPMAssertionLevelOn),
      "Hank caffeinate session" as CFString,
      &assertionID
    )
    guard assertionID != 0 else {
      onUpdate(nil)
      return
    }
    endsAt = duration.map { Date().addingTimeInterval($0) }
    if let duration {
      onUpdate(Self.message(remaining: duration))
      timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
        MainActor.assumeIsolated {
          guard let self, let endsAt = self.endsAt else { return }
          let remaining = endsAt.timeIntervalSinceNow
          guard remaining > 0 else {
            self.stop()
            onUpdate(nil)
            return
          }
          onUpdate(Self.message(remaining: remaining))
        }
      }
    } else {
      onUpdate("Keeping Mac awake · indefinitely")
    }
  }

  func stop() {
    timer?.invalidate()
    timer = nil
    endsAt = nil
    guard assertionID != 0 else { return }
    IOPMAssertionRelease(assertionID)
    assertionID = 0
  }

  private static func message(remaining: TimeInterval) -> String {
    let seconds = max(0, Int(remaining.rounded(.up)))
    let hours = seconds / 3_600
    let minutes = seconds % 3_600 / 60
    let remainder = seconds % 60
    let time = hours > 0
      ? String(format: "%d:%02d:%02d", hours, minutes, remainder)
      : String(format: "%02d:%02d", minutes, remainder)
    return "Keeping Mac awake · \(time)"
  }
}

private final class SpeechRecognitionCompletion: @unchecked Sendable {
  private let lock = NSLock()
  private var continuation: CheckedContinuation<String, Error>?

  init(_ continuation: CheckedContinuation<String, Error>) {
    self.continuation = continuation
  }

  func resume(returning value: String) {
    take()?.resume(returning: value)
  }

  func resume(throwing error: Error) {
    take()?.resume(throwing: error)
  }

  private func take() -> CheckedContinuation<String, Error>? {
    lock.lock()
    defer { lock.unlock() }
    let value = continuation
    continuation = nil
    return value
  }
}

@MainActor
private final class ScreenRecordingService: NSObject,
  @preconcurrency SCContentSharingPickerObserver,
  @preconcurrency SCRecordingOutputDelegate,
  @preconcurrency SCStreamDelegate
{
  private let destinationDirectory: URL
  private let activityChanged: @MainActor (String?) -> Void
  private let picker = SCContentSharingPicker.shared
  private var stream: SCStream?
  private var recordingOutput: SCRecordingOutput?
  private var destination: URL?

  init(
    destinationDirectory: URL,
    activityChanged: @escaping @MainActor (String?) -> Void
  ) {
    self.destinationDirectory = destinationDirectory
    self.activityChanged = activityChanged
    super.init()
    picker.add(self)
  }

  deinit {
    let currentPicker = picker
    currentPicker.isActive = false
    currentPicker.remove(self)
  }

  func toggle() async throws {
    if let stream {
      try await stream.stopCapture()
      finishRecording(reveal: true)
      return
    }
    try FileManager.default.createDirectory(
      at: destinationDirectory,
      withIntermediateDirectories: true
    )
    var configuration = SCContentSharingPickerConfiguration()
    configuration.allowedPickerModes = [.singleDisplay, .singleWindow, .singleApplication]
    configuration.excludedBundleIDs = [Bundle.main.bundleIdentifier ?? "com.piranav.Hank"]
    configuration.allowsChangingSelectedContent = true
    picker.defaultConfiguration = configuration
    picker.maximumStreamCount = 1
    picker.isActive = true
    picker.present()
  }

  func contentSharingPicker(
    _ picker: SCContentSharingPicker,
    didCancelFor stream: SCStream?
  ) {
    if self.stream == nil { picker.isActive = false }
  }

  func contentSharingPicker(
    _ picker: SCContentSharingPicker,
    didUpdateWith filter: SCContentFilter,
    for stream: SCStream?
  ) {
    guard stream == nil, self.stream == nil else { return }
    Task { @MainActor [weak self] in
      await self?.start(filter: filter)
    }
  }

  func contentSharingPickerStartDidFailWithError(_ error: any Error) {
    picker.isActive = false
    activityChanged(nil)
    present(error: error)
  }

  func stream(_ stream: SCStream, didStopWithError error: any Error) {
    finishRecording(reveal: false)
    present(error: error)
  }

  func recordingOutputDidStartRecording(_ recordingOutput: SCRecordingOutput) {
    activityChanged("Recording screen")
  }

  func recordingOutput(
    _ recordingOutput: SCRecordingOutput,
    didFailWithError error: any Error
  ) {
    finishRecording(reveal: false)
    present(error: error)
  }

  func recordingOutputDidFinishRecording(_ recordingOutput: SCRecordingOutput) {
    finishRecording(reveal: true)
  }

  private func start(filter: SCContentFilter) async {
    do {
      let timestamp = DateFormatter.localizedString(
        from: Date(),
        dateStyle: .short,
        timeStyle: .medium
      )
      .replacingOccurrences(of: "/", with: "-")
      .replacingOccurrences(of: ":", with: ".")
      let destination = destinationDirectory.appending(
        path: "Hank Recording \(timestamp).mp4"
      )
      let streamConfiguration = SCStreamConfiguration()
      streamConfiguration.width = max(
        2,
        Int(filter.contentRect.width * CGFloat(filter.pointPixelScale))
      )
      streamConfiguration.height = max(
        2,
        Int(filter.contentRect.height * CGFloat(filter.pointPixelScale))
      )
      streamConfiguration.showsCursor = true
      streamConfiguration.queueDepth = 5
      streamConfiguration.capturesAudio = true

      let outputConfiguration = SCRecordingOutputConfiguration()
      outputConfiguration.outputURL = destination
      outputConfiguration.outputFileType = .mp4
      outputConfiguration.videoCodecType = .h264
      let recordingOutput = SCRecordingOutput(
        configuration: outputConfiguration,
        delegate: self
      )
      let stream = SCStream(
        filter: filter,
        configuration: streamConfiguration,
        delegate: self
      )
      try stream.addRecordingOutput(recordingOutput)
      self.destination = destination
      self.recordingOutput = recordingOutput
      self.stream = stream
      try await stream.startCapture()
    } catch {
      finishRecording(reveal: false)
      present(error: error)
    }
  }

  private func finishRecording(reveal: Bool) {
    let completedURL = destination
    stream = nil
    recordingOutput = nil
    destination = nil
    picker.isActive = false
    activityChanged(nil)
    if reveal, let completedURL, FileManager.default.fileExists(atPath: completedURL.path) {
      NSWorkspace.shared.activateFileViewerSelecting([completedURL])
    }
  }

  private func present(error: any Error) {
    let alert = NSAlert(error: error)
    alert.messageText = "Screen Recording Failed"
    NSApp.activate()
    alert.runModal()
  }
}

@MainActor
private final class AudioRecordingService {
  private let engine = AVAudioEngine()
  private var file: AVAudioFile?
  private(set) var isRecording = false
  private var destination: URL?

  func start(destination: URL) throws {
    guard !isRecording else { return }
    let input = engine.inputNode
    let format = input.outputFormat(forBus: 0)
    let file = try AVAudioFile(forWriting: destination, settings: format.settings)
    input.installTap(onBus: 0, bufferSize: 4_096, format: format) { buffer, _ in
      try? file.write(from: buffer)
    }
    engine.prepare()
    try engine.start()
    self.file = file
    self.destination = destination
    isRecording = true
  }

  func stop() throws -> URL? {
    guard isRecording else { return destination }
    engine.inputNode.removeTap(onBus: 0)
    engine.stop()
    file = nil
    isRecording = false
    return destination
  }
}
