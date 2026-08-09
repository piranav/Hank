@preconcurrency import AppKit
@preconcurrency import CoreAudio
import Darwin
import Foundation
import HankKernel
@preconcurrency import IOBluetooth
import IOKit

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
      caffeinateCommand(),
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

  private static func caffeinateCommand() -> CommandDescriptor {
    CommandDescriptor(
      id: "builtin.utility.caffeinate",
      title: "Keep Mac Awake",
      subtitle: "15 minutes, 30 minutes, one hour, custom, or indefinitely",
      icon: .systemSymbol("cup.and.heat.waves.fill"),
      kind: .utility(UtilityMetadata(identifier: "caffeinate", argument: "900")),
      actions: [
        utilityAction("Keep Awake for 15 Minutes", argumentHint: "caffeinate:900"),
        utilityAction("Keep Awake for 30 Minutes", argumentHint: "caffeinate:1800"),
        utilityAction("Keep Awake for One Hour", argumentHint: "caffeinate:3600"),
        utilityAction("Keep Awake for Custom Duration…", argumentHint: "caffeinate:custom"),
        utilityAction("Keep Awake Indefinitely", argumentHint: "caffeinate:indefinite"),
        utilityAction("Cancel Caffeinate Session", argumentHint: "caffeinate:cancel"),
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
    let applications = Dictionary(
      uniqueKeysWithValues: NSWorkspace.shared.runningApplications.map {
        ($0.processIdentifier, $0)
      })
    let first = processSnapshots()
    Thread.sleep(forTimeInterval: 0.05)
    let second = Dictionary(uniqueKeysWithValues: processSnapshots().map { ($0.pid, $0) })
    return first.compactMap { process in
      guard process.pid != getpid() else { return nil }
      let next = second[process.pid]
      let cpuPercent = next.map {
        max(0, Double($0.cpuNanoseconds - process.cpuNanoseconds) / 50_000_000 * 100)
      } ?? 0
      let application = applications[process.pid]
      return CommandDescriptor(
        id: CommandID(rawValue: "process.\(process.pid)"),
        title: application?.localizedName ?? process.name,
        subtitle: String(
          format: "PID %d · %.1f%% CPU · %.1f MB resident",
          process.pid, cpuPercent, Double(process.residentBytes) / 1_048_576),
        icon: application?.bundleURL.map(IconSource.application) ?? .systemSymbol("terminal"),
        kind: .utility(
          UtilityMetadata(identifier: "process", argument: String(process.pid))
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
    }.sorted { lhs, rhs in
      lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
    }
  }

  private func monitorCommands() -> [CommandDescriptor] {
    let processInfo = ProcessInfo.processInfo
    let memory = memoryMetrics()
    let disk = try? FileManager.default.attributesOfFileSystem(forPath: NSHomeDirectory())
    let freeDiskGB = (disk?[.systemFreeSize] as? NSNumber).map { $0.doubleValue / 1_073_741_824 }
    let cpuPercent = currentCPUPercent()
    let battery = batteryMetrics()
    return [
      metric(
        "CPU",
        String(
          format: "%.1f%% current use · %d logical cores", cpuPercent,
          processInfo.processorCount),
        "cpu"),
      metric(
        "Memory",
        String(
          format: "%.1f GB used of %.1f GB",
          memory.usedBytes / 1_073_741_824,
          Double(processInfo.physicalMemory) / 1_073_741_824),
        "memorychip"),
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

  private struct ProcessSnapshot {
    let pid: pid_t
    let name: String
    let residentBytes: UInt64
    let cpuNanoseconds: UInt64
  }

  private func processSnapshots() -> [ProcessSnapshot] {
    let capacity = max(Int(proc_listallpids(nil, 0)), 1)
    var pids = [pid_t](repeating: 0, count: capacity)
    let byteCount = pids.count * MemoryLayout<pid_t>.size
    let count = pids.withUnsafeMutableBytes {
      Int(proc_listallpids($0.baseAddress, Int32(byteCount)))
    }
    return pids.prefix(max(0, min(count, pids.count))).compactMap { pid in
      guard pid > 0 else { return nil }
      var info = proc_taskinfo()
      let size = MemoryLayout<proc_taskinfo>.size
      guard proc_pidinfo(pid, PROC_PIDTASKINFO, 0, &info, Int32(size)) == size else {
        return nil
      }
      var nameBuffer = [CChar](repeating: 0, count: Int(MAXPATHLEN))
      let nameLength = proc_name(pid, &nameBuffer, UInt32(nameBuffer.count))
      let name = nameLength > 0
        ? String(
          decoding: nameBuffer.prefix(Int(nameLength)).map { UInt8(bitPattern: $0) },
          as: UTF8.self)
        : "Process \(pid)"
      return ProcessSnapshot(
        pid: pid,
        name: name,
        residentBytes: info.pti_resident_size,
        cpuNanoseconds: info.pti_total_user + info.pti_total_system
      )
    }
  }

  private func currentCPUPercent() -> Double {
    guard let first = cpuTicks() else { return 0 }
    Thread.sleep(forTimeInterval: 0.05)
    guard let second = cpuTicks() else { return 0 }
    let idle = Double(second.idle - first.idle)
    let total = Double(second.total - first.total)
    return total > 0 ? (total - idle) / total * 100 : 0
  }

  private func cpuTicks() -> (idle: UInt64, total: UInt64)? {
    var info = host_cpu_load_info()
    var count = mach_msg_type_number_t(
      MemoryLayout<host_cpu_load_info_data_t>.size / MemoryLayout<integer_t>.size)
    let result = withUnsafeMutablePointer(to: &info) { pointer in
      pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
        host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &count)
      }
    }
    guard result == KERN_SUCCESS else { return nil }
    let user = UInt64(info.cpu_ticks.0)
    let system = UInt64(info.cpu_ticks.1)
    let idle = UInt64(info.cpu_ticks.2)
    let nice = UInt64(info.cpu_ticks.3)
    return (idle, user + system + idle + nice)
  }

  private func memoryMetrics() -> (usedBytes: Double, compressedBytes: Double) {
    var info = vm_statistics64()
    var count = mach_msg_type_number_t(
      MemoryLayout<vm_statistics64_data_t>.size / MemoryLayout<integer_t>.size)
    let result = withUnsafeMutablePointer(to: &info) { pointer in
      pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
        host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
      }
    }
    guard result == KERN_SUCCESS else { return (0, 0) }
    var pageSizeValue: vm_size_t = 0
    guard host_page_size(mach_host_self(), &pageSizeValue) == KERN_SUCCESS else {
      return (0, 0)
    }
    let pageSize = Double(pageSizeValue)
    let usedPages = Double(
      info.active_count + info.inactive_count + info.wire_count + info.compressor_page_count)
    return (usedPages * pageSize, Double(info.compressor_page_count) * pageSize)
  }

  private func batteryMetrics() -> String {
    let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
    guard service != 0 else { return "No internal battery" }
    defer { IOObjectRelease(service) }
    var properties: Unmanaged<CFMutableDictionary>?
    guard IORegistryEntryCreateCFProperties(service, &properties, kCFAllocatorDefault, 0)
      == KERN_SUCCESS,
      let values = properties?.takeRetainedValue() as? [String: Any]
    else { return "Battery metrics unavailable" }
    let current = (values["CurrentCapacity"] as? NSNumber)?.doubleValue ?? 0
    let maximum = (values["MaxCapacity"] as? NSNumber)?.doubleValue ?? 0
    let design = (values["DesignCapacity"] as? NSNumber)?.doubleValue ?? 0
    let cycles = (values["CycleCount"] as? NSNumber)?.intValue
    let charge = maximum > 0 ? current / maximum * 100 : 0
    let health = design > 0 ? maximum / design * 100 : 0
    let cycleText = cycles.map { " · \($0) cycles" } ?? ""
    return String(format: "%.0f%% charged · %.0f%% health", charge, health) + cycleText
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
