@preconcurrency import AppKit
@preconcurrency import CoreAudio
import Darwin
import Foundation
import HankKernel
@preconcurrency import IOBluetooth

public enum SystemUtilityScope {
  public static let bluetooth: CommandScopeID = "utility.bluetooth"
  public static let audioOutput: CommandScopeID = "utility.audio-output"
  public static let audioInput: CommandScopeID = "utility.audio-input"
  public static let displayResolution: CommandScopeID = "utility.display-resolution"
  public static let shortcuts: CommandScopeID = "utility.shortcuts"
  public static let volumes: CommandScopeID = "utility.volumes"
  public static let processes: CommandScopeID = "utility.processes"
  public static let monitor: CommandScopeID = "utility.monitor"
}

public enum SystemUtilityActionID {
  public static let run: CommandActionID = "utility.run"
  public static let stopAndTranscribe: CommandActionID = "utility.audio-stop-and-transcribe"
  public static let terminateProcess: CommandActionID = "utility.terminate-process"
  public static let forceTerminateProcess: CommandActionID = "utility.force-terminate-process"
}

public enum SystemUtilityCommandFactory {
  public static func rootCommands() -> [CommandDescriptor] {
    var commands = [
      direct("sleep", "Sleep Mac", "Put this Mac to sleep", "moon.zzz.fill", destructive: false),
      direct("restart", "Restart Mac", "Restart after confirmation", "restart", destructive: true),
      direct(
        "shutdown", "Shut Down Mac", "Shut down after confirmation", "power", destructive: true),
      direct(
        "logout", "Log Out", "Log out after confirmation", "rectangle.portrait.and.arrow.right",
        destructive: true),
      direct(
        "display-sleep", "Turn Display Off", "Put connected displays to sleep", "display",
        destructive: false),
      direct(
        "empty-trash", "Empty Trash", "Permanently delete Trash contents", "trash.fill",
        destructive: true),
      direct("wifi-toggle", "Toggle Wi-Fi", "Turn Wi-Fi on or off", "wifi", destructive: false),
      direct(
        "dark-mode-toggle", "Toggle Dark Mode", "Switch the system appearance",
        "circle.lefthalf.filled", destructive: false),
      direct(
        "hidden-files-toggle", "Toggle Finder Hidden Files", "Show or hide dotfiles in Finder",
        "eye.slash", destructive: false),
      direct(
        "flush-dns-copy", "Copy Flush DNS Command", "Copy a safe command for Terminal", "network",
        destructive: false),
      direct(
        "screenshot", "Take Screenshot", "Use the system capture selection UI", "camera.viewfinder",
        destructive: false),
      direct(
        "screen-recording", "Record Screen", "Use the system screen-recording UI", "record.circle",
        destructive: false),
      audioRecordingCommand(),
      direct(
        "caffeinate", "Keep Mac Awake", "Start or stop a caffeinate session",
        "cup.and.heat.waves.fill", destructive: false),
      direct(
        "focus-shortcuts", "Run a Focus Shortcut", "Run a user-configured Shortcut", "moon.stars",
        destructive: false, scope: SystemUtilityScope.shortcuts),
      direct(
        "bluetooth-devices", "Bluetooth Devices", "Connect or disconnect paired devices",
        "bluetooth", destructive: false, scope: SystemUtilityScope.bluetooth),
      direct(
        "audio-output", "Switch Audio Output", "Choose the default output device",
        "speaker.wave.2.fill", destructive: false, scope: SystemUtilityScope.audioOutput),
      direct(
        "audio-input", "Switch Audio Input", "Choose the default microphone", "mic.fill",
        destructive: false, scope: SystemUtilityScope.audioInput),
      direct(
        "display-resolution", "Change Display Resolution", "Choose a mode with timed rollback",
        "rectangle.inset.filled", destructive: false, scope: SystemUtilityScope.displayResolution),
      direct(
        "eject-volume", "Eject Volume", "Safely eject a removable volume", "eject.fill",
        destructive: false, scope: SystemUtilityScope.volumes),
      direct(
        "processes", "Processes", "Inspect and terminate running applications", "cpu",
        destructive: false, scope: SystemUtilityScope.processes),
      direct(
        "system-monitor", "System Monitor", "CPU, memory, disk, and battery overview",
        "gauge.with.dots.needle.67percent", destructive: false, scope: SystemUtilityScope.monitor),
    ]
    commands.append(
      CommandDescriptor(
        id: "builtin.audio.volume",
        title: "Set System Volume",
        subtitle: "Choose mute or a common output level from Actions",
        icon: .systemSymbol("speaker.wave.3.fill"),
        kind: .utility(UtilityMetadata(identifier: "audio-volume", argument: "50")),
        actions: [
          utilityAction("Set Volume to 25%", argumentHint: "volume:25"),
          utilityAction("Set Volume to 50%", argumentHint: "volume:50"),
          utilityAction("Set Volume to 75%", argumentHint: "volume:75"),
          utilityAction("Set Volume to 100%", argumentHint: "volume:100"),
          utilityAction("Toggle Mute", argumentHint: "volume:mute"),
        ]
      ))
    return commands
  }

  private static func direct(
    _ identifier: String,
    _ title: String,
    _ subtitle: String,
    _ icon: String,
    destructive: Bool,
    scope: CommandScopeID? = nil
  ) -> CommandDescriptor {
    if let scope {
      return CommandDescriptor(
        id: CommandID(rawValue: "builtin.utility.\(identifier)"),
        title: title,
        subtitle: subtitle,
        icon: .systemSymbol(icon),
        mode: .view(scope),
        kind: .scope(scope),
        actions: [CommandActionDescriptor(id: ScopeActionID.open, title: "Open", shortcutHint: "↩")]
      )
    }
    return CommandDescriptor(
      id: CommandID(rawValue: "builtin.utility.\(identifier)"),
      title: title,
      subtitle: subtitle,
      icon: .systemSymbol(icon),
      kind: .utility(UtilityMetadata(identifier: identifier)),
      actions: [
        CommandActionDescriptor(
          id: SystemUtilityActionID.run,
          title: title,
          shortcutHint: "↩",
          role: destructive ? .destructive : .normal
        )
      ]
    )
  }

  private static func audioRecordingCommand() -> CommandDescriptor {
    CommandDescriptor(
      id: "builtin.utility.audio-recording",
      title: "Start or Stop Audio Recording",
      subtitle: "Record locally, with optional on-device transcription",
      icon: .systemSymbol("waveform"),
      kind: .utility(UtilityMetadata(identifier: "audio-recording")),
      actions: [
        CommandActionDescriptor(
          id: SystemUtilityActionID.run,
          title: "Start or Stop Recording",
          shortcutHint: "↩"
        ),
        CommandActionDescriptor(
          id: SystemUtilityActionID.stopAndTranscribe,
          title: "Stop and Transcribe On Device"
        ),
      ]
    )
  }

  private static func utilityAction(_ title: String, argumentHint: String)
    -> CommandActionDescriptor
  {
    CommandActionDescriptor(
      id: CommandActionID(rawValue: "utility.run.\(argumentHint)"),
      title: title
    )
  }
}

public struct SystemUtilityProvider: CommandProvider {
  public let id: ProviderID = "system-utilities"
  public let scopes: Set<CommandScopeID> = [
    SystemUtilityScope.bluetooth,
    SystemUtilityScope.audioOutput,
    SystemUtilityScope.audioInput,
    SystemUtilityScope.displayResolution,
    SystemUtilityScope.shortcuts,
    SystemUtilityScope.volumes,
    SystemUtilityScope.processes,
    SystemUtilityScope.monitor,
  ]

  public init() {}

  public func rootCommands() async -> [CommandDescriptor] {
    SystemUtilityCommandFactory.rootCommands()
  }

  public func search(_ request: ProviderSearchRequest) -> AsyncThrowingStream<SearchBatch, Error> {
    AsyncThrowingStream { continuation in
      let task = Task {
        var commands: [CommandDescriptor]
        switch request.scope {
        case SystemUtilityScope.bluetooth: commands = bluetoothCommands()
        case SystemUtilityScope.audioOutput: commands = audioCommands(input: false)
        case SystemUtilityScope.audioInput: commands = audioCommands(input: true)
        case SystemUtilityScope.displayResolution: commands = displayCommands()
        case SystemUtilityScope.shortcuts: commands = await shortcutCommands()
        case SystemUtilityScope.volumes: commands = volumeCommands()
        case SystemUtilityScope.processes: commands = processCommands()
        case SystemUtilityScope.monitor: commands = monitorCommands()
        default: commands = []
        }
        let query = SearchNormalization.normalize(request.query)
        if !query.isEmpty {
          commands = commands.filter {
            SearchNormalization.normalize("\($0.title) \($0.subtitle ?? "")").contains(query)
          }
        }
        let results = commands.prefix(request.limit).enumerated().map { offset, command in
          RankedResult(
            command: command,
            score: Double(10_000 - offset),
            matchedCharacterOffsets: [],
            isFavorite: false
          )
        }
        continuation.yield(
          SearchBatch(
            providerID: id,
            scope: request.scope,
            revision: request.revision,
            results: results
          ))
        continuation.finish()
      }
      continuation.onTermination = { _ in task.cancel() }
    }
  }

  private func bluetoothCommands() -> [CommandDescriptor] {
    let devices = (IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice]) ?? []
    return devices.map { device in
      let connected = device.isConnected()
      return utilityResult(
        id: "bluetooth.\(device.addressString ?? UUID().uuidString)",
        title: device.name ?? "Bluetooth Device",
        subtitle: connected ? "Connected" : "Disconnected",
        icon: "bluetooth",
        identifier: connected ? "bluetooth-disconnect" : "bluetooth-connect",
        argument: device.addressString,
        actionTitle: connected ? "Disconnect" : "Connect"
      )
    }
  }

  private func audioCommands(input: Bool) -> [CommandDescriptor] {
    audioDevices().map { device in
      utilityResult(
        id: "audio.\(input ? "input" : "output").\(device.id)",
        title: device.name,
        subtitle: "Audio device \(device.id)",
        icon: input ? "mic.fill" : "speaker.wave.2.fill",
        identifier: input ? "audio-input" : "audio-output",
        argument: String(device.id),
        actionTitle: input ? "Use as Input" : "Use as Output"
      )
    }
  }

  private func displayCommands() -> [CommandDescriptor] {
    var count: UInt32 = 0
    CGGetActiveDisplayList(0, nil, &count)
    var displays = [CGDirectDisplayID](repeating: 0, count: Int(count))
    CGGetActiveDisplayList(count, &displays, &count)
    return displays.flatMap { displayID -> [CommandDescriptor] in
      guard let modes = CGDisplayCopyAllDisplayModes(displayID, nil) as? [CGDisplayMode] else {
        return []
      }
      var seen: Set<String> = []
      return modes.compactMap { mode in
        let key = "\(mode.width)x\(mode.height)@\(Int(mode.refreshRate.rounded()))"
        guard seen.insert(key).inserted else { return nil }
        let argument =
          "\(displayID)|\(mode.width)|\(mode.height)|\(mode.refreshRate)|\(mode.ioDisplayModeID)"
        return utilityResult(
          id: "display.\(displayID).\(mode.ioDisplayModeID)",
          title: "\(mode.width) × \(mode.height)",
          subtitle: mode.refreshRate > 0
            ? "Display \(displayID) · \(Int(mode.refreshRate.rounded())) Hz"
            : "Display \(displayID)",
          icon: "display",
          identifier: "display-resolution",
          argument: argument,
          actionTitle: "Use Resolution"
        )
      }
    }
  }

  private func shortcutCommands() async -> [CommandDescriptor] {
    let process = Process()
    let output = Pipe()
    process.executableURL = URL(filePath: "/usr/bin/shortcuts")
    process.arguments = ["list"]
    process.standardOutput = output
    guard (try? process.run()) != nil else { return [] }
    process.waitUntilExit()
    let data = output.fileHandleForReading.readDataToEndOfFile()
    return String(decoding: data, as: UTF8.self).split(separator: "\n").map { name in
      utilityResult(
        id: "shortcut.\(name)",
        title: String(name),
        subtitle: "Run with the Shortcuts app",
        icon: "square.stack.3d.up.fill",
        identifier: "shortcut-run",
        argument: String(name),
        actionTitle: "Run Shortcut"
      )
    }
  }

  private func volumeCommands() -> [CommandDescriptor] {
    let keys: Set<URLResourceKey> = [.volumeIsRemovableKey, .volumeIsEjectableKey, .volumeNameKey]
    let urls =
      FileManager.default.mountedVolumeURLs(
        includingResourceValuesForKeys: Array(keys),
        options: [.skipHiddenVolumes]
      ) ?? []
    return urls.compactMap { url in
      guard let values = try? url.resourceValues(forKeys: keys),
        values.volumeIsRemovable == true || values.volumeIsEjectable == true
      else { return nil }
      return utilityResult(
        id: "volume.\(url.path)",
        title: values.volumeName ?? url.lastPathComponent,
        subtitle: url.path,
        icon: "externaldrive.fill.badge.minus",
        identifier: "volume-eject",
        argument: url.path,
        actionTitle: "Eject"
      )
    }
  }

  private func processCommands() -> [CommandDescriptor] {
    NSWorkspace.shared.runningApplications.compactMap { application in
      guard application.processIdentifier > 0, application.localizedName != nil else { return nil }
      let metrics = processMetrics(pid: application.processIdentifier)
      return CommandDescriptor(
        id: CommandID(rawValue: "process.\(application.processIdentifier)"),
        title: application.localizedName ?? "Process",
        subtitle: "PID \(application.processIdentifier) · \(metrics)",
        icon: application.bundleURL.map(IconSource.application) ?? .systemSymbol("app"),
        kind: .utility(
          UtilityMetadata(identifier: "process", argument: String(application.processIdentifier))
        ),
        actions: [
          CommandActionDescriptor(id: SystemUtilityActionID.terminateProcess, title: "Quit"),
          CommandActionDescriptor(
            id: SystemUtilityActionID.forceTerminateProcess,
            title: "Force Quit…",
            role: .destructive
          ),
        ]
      )
    }
  }

  private func monitorCommands() -> [CommandDescriptor] {
    let processInfo = ProcessInfo.processInfo
    let physicalMemoryGB = Double(processInfo.physicalMemory) / 1_073_741_824
    let disk = try? FileManager.default.attributesOfFileSystem(forPath: NSHomeDirectory())
    let freeDiskGB = (disk?[.systemFreeSize] as? NSNumber).map { $0.doubleValue / 1_073_741_824 }
    var loads = [Double](repeating: 0, count: 3)
    _ = getloadavg(&loads, 3)
    let loadPercent = loads[0] / Double(max(processInfo.processorCount, 1)) * 100
    let battery =
      processOutput("/usr/bin/pmset", arguments: ["-g", "batt"])
      .split(separator: "\n").last.map(String.init) ?? "Battery unavailable"
    return [
      metric(
        "CPU",
        String(
          format: "%.1f%% 1-minute load · %d logical cores", loadPercent,
          processInfo.processorCount),
        "cpu"),
      metric("Memory", String(format: "%.1f GB physical memory", physicalMemoryGB), "memorychip"),
      metric(
        "Disk", freeDiskGB.map { String(format: "%.1f GB free", $0) } ?? "Unavailable",
        "internaldrive"),
      metric("Battery", battery, "battery.75percent"),
      metric("Uptime", Self.duration(processInfo.systemUptime), "clock"),
    ]
  }

  private func utilityResult(
    id: String,
    title: String,
    subtitle: String,
    icon: String,
    identifier: String,
    argument: String?,
    actionTitle: String
  ) -> CommandDescriptor {
    CommandDescriptor(
      id: CommandID(rawValue: id),
      title: title,
      subtitle: subtitle,
      icon: .systemSymbol(icon),
      kind: .utility(UtilityMetadata(identifier: identifier, argument: argument)),
      actions: [
        CommandActionDescriptor(
          id: SystemUtilityActionID.run, title: actionTitle, shortcutHint: "↩")
      ]
    )
  }

  private func metric(_ title: String, _ subtitle: String, _ icon: String) -> CommandDescriptor {
    CommandDescriptor(
      id: CommandID(rawValue: "monitor.\(title.lowercased())"),
      title: title,
      subtitle: subtitle,
      icon: .systemSymbol(icon),
      kind: .utility(UtilityMetadata(identifier: "monitor")),
      actions: []
    )
  }

  private static func duration(_ seconds: TimeInterval) -> String {
    let days = Int(seconds) / 86_400
    let hours = Int(seconds) % 86_400 / 3_600
    return "\(days)d \(hours)h uptime"
  }

  private func processMetrics(pid: pid_t) -> String {
    var info = proc_taskinfo()
    let size = MemoryLayout<proc_taskinfo>.size
    let result = proc_pidinfo(pid, PROC_PIDTASKINFO, 0, &info, Int32(size))
    guard result == size else { return "Metrics unavailable" }
    let memoryMB = Double(info.pti_resident_size) / 1_048_576
    let cpuSeconds = Double(info.pti_total_user + info.pti_total_system) / 1_000_000_000
    return String(format: "%.1f MB · %.1f s CPU", memoryMB, cpuSeconds)
  }

  private func processOutput(_ executable: String, arguments: [String]) -> String {
    let process = Process()
    let output = Pipe()
    process.executableURL = URL(filePath: executable)
    process.arguments = arguments
    process.standardOutput = output
    process.standardError = FileHandle.nullDevice
    guard (try? process.run()) != nil else { return "" }
    process.waitUntilExit()
    return String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
  }

  private func audioDevices() -> [(id: AudioDeviceID, name: String)] {
    var address = AudioObjectPropertyAddress(
      mSelector: kAudioHardwarePropertyDevices,
      mScope: kAudioObjectPropertyScopeGlobal,
      mElement: kAudioObjectPropertyElementMain
    )
    var size: UInt32 = 0
    guard
      AudioObjectGetPropertyDataSize(
        AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size) == noErr
    else {
      return []
    }
    var devices = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
    guard
      AudioObjectGetPropertyData(
        AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &devices) == noErr
    else {
      return []
    }
    return devices.map { deviceID in
      var nameAddress = AudioObjectPropertyAddress(
        mSelector: kAudioObjectPropertyName,
        mScope: kAudioObjectPropertyScopeGlobal,
        mElement: kAudioObjectPropertyElementMain
      )
      var unmanagedName: Unmanaged<CFString>?
      var nameSize = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
      _ = AudioObjectGetPropertyData(
        deviceID, &nameAddress, 0, nil, &nameSize, &unmanagedName)
      let name = unmanagedName?.takeUnretainedValue() as String? ?? "Audio Device"
      return (deviceID, name)
    }
  }
}
