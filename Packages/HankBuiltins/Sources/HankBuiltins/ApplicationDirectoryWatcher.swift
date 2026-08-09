@preconcurrency import CoreServices
import Foundation

public final class ApplicationDirectoryWatcher: @unchecked Sendable {
  private let queue = DispatchQueue(label: "com.piranav.Hank.application-watcher", qos: .utility)
  private let onChange: @Sendable () -> Void
  private var stream: FSEventStreamRef?

  public init(paths: [String], onChange: @escaping @Sendable () -> Void) {
    self.onChange = onChange
    guard !paths.isEmpty else { return }

    var context = FSEventStreamContext(
      version: 0,
      info: Unmanaged.passUnretained(self).toOpaque(),
      retain: nil,
      release: nil,
      copyDescription: nil
    )
    let callback: FSEventStreamCallback = { _, contextInfo, _, _, _, _ in
      guard let contextInfo else { return }
      let watcher = Unmanaged<ApplicationDirectoryWatcher>
        .fromOpaque(contextInfo)
        .takeUnretainedValue()
      watcher.onChange()
    }
    let flags = FSEventStreamCreateFlags(
      kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagWatchRoot
    )
    stream = FSEventStreamCreate(
      kCFAllocatorDefault,
      callback,
      &context,
      paths as CFArray,
      FSEventStreamEventId(kFSEventStreamEventIdSinceNow),
      0.75,
      flags
    )
    if let stream {
      FSEventStreamSetDispatchQueue(stream, queue)
      FSEventStreamStart(stream)
    }
  }

  deinit {
    guard let stream else { return }
    FSEventStreamStop(stream)
    FSEventStreamInvalidate(stream)
    FSEventStreamRelease(stream)
  }
}
