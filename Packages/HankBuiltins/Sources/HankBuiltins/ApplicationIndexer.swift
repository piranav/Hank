@preconcurrency import CoreServices
import Foundation
import HankKernel

public struct ApplicationIndexSnapshot: Codable, Sendable {
  public static let schemaVersion = 1

  public let schemaVersion: Int
  public let generatedAt: Date
  public let applications: [ApplicationRecord]

  public init(generatedAt: Date = Date(), applications: [ApplicationRecord]) {
    schemaVersion = Self.schemaVersion
    self.generatedAt = generatedAt
    self.applications = applications
  }
}

public actor ApplicationIndexer {
  private let fileManager: FileManager
  private let snapshotURL: URL
  private let roots: [URL]

  public init(
    snapshotURL: URL,
    roots: [URL] = ApplicationIndexer.defaultRoots(),
    fileManager: FileManager = .default
  ) {
    self.snapshotURL = snapshotURL
    self.roots = roots
    self.fileManager = fileManager
  }

  public static func defaultRoots(
    homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
  ) -> [URL] {
    [
      homeDirectory.appending(path: "Applications", directoryHint: .isDirectory),
      URL(filePath: "/Applications", directoryHint: .isDirectory),
      URL(filePath: "/System/Applications", directoryHint: .isDirectory),
      URL(filePath: "/System/Library/CoreServices", directoryHint: .isDirectory),
      URL(filePath: "/opt/homebrew/Caskroom", directoryHint: .isDirectory),
    ]
  }

  public func cachedApplications() -> [ApplicationRecord] {
    guard
      let data = try? Data(contentsOf: snapshotURL),
      let snapshot = try? JSONDecoder.hankSnapshotDecoder.decode(
        ApplicationIndexSnapshot.self, from: data),
      snapshot.schemaVersion == ApplicationIndexSnapshot.schemaVersion
    else {
      return []
    }
    return snapshot.applications.filter { fileManager.fileExists(atPath: $0.bundleURL.path) }
  }

  public func rebuild() -> [ApplicationRecord] {
    var discovered: [ApplicationRecord] = []
    for root in roots where fileManager.fileExists(atPath: root.path) {
      discovered.append(contentsOf: applications(in: root))
    }

    let deduplicated = deduplicate(discovered)
      .sorted { lhs, rhs in
        let comparison = lhs.displayName.localizedStandardCompare(rhs.displayName)
        if comparison != .orderedSame { return comparison == .orderedAscending }
        return lhs.bundleURL.path < rhs.bundleURL.path
      }
    persist(deduplicated)
    return deduplicated
  }

  public func watchedPaths() -> [String] {
    roots.filter { fileManager.fileExists(atPath: $0.path) }.map(\.path)
  }

  private func applications(in root: URL) -> [ApplicationRecord] {
    var applications: [ApplicationRecord] = []
    if let directChildren = try? fileManager.contentsOfDirectory(
      at: root,
      includingPropertiesForKeys: nil,
      options: []
    ) {
      for candidate in directChildren
      where
        !candidate.lastPathComponent.hasPrefix(".")
        && candidate.pathExtension.caseInsensitiveCompare("app") == .orderedSame
      {
        let resolved = candidate.resolvingSymlinksInPath().standardizedFileURL
        if let record = record(for: resolved, publicURL: candidate.standardizedFileURL) {
          applications.append(record)
        }
      }
    }

    guard
      let enumerator = fileManager.enumerator(
        at: root,
        includingPropertiesForKeys: nil,
        options: [.skipsHiddenFiles],
        errorHandler: { _, _ in true }
      )
    else {
      return applications
    }

    while let candidate = enumerator.nextObject() as? URL {
      guard candidate.pathExtension.caseInsensitiveCompare("app") == .orderedSame else { continue }
      enumerator.skipDescendants()
      let resolved = candidate.resolvingSymlinksInPath().standardizedFileURL
      guard let record = record(for: resolved, publicURL: candidate.standardizedFileURL) else {
        continue
      }
      applications.append(record)
    }
    return applications
  }

  private func record(for inspectedURL: URL, publicURL: URL) -> ApplicationRecord? {
    guard let bundle = Bundle(url: inspectedURL) else { return nil }
    let localizedInfo = bundle.localizedInfoDictionary
    let info = bundle.infoDictionary
    guard let executable = info?["CFBundleExecutable"] as? String, !executable.isEmpty else {
      return nil
    }
    guard (info?["LSBackgroundOnly"] as? Bool) != true else { return nil }
    guard (info?["LSUIElement"] as? Bool) != true else { return nil }

    let displayName =
      (localizedInfo?["CFBundleDisplayName"] as? String)
      ?? (localizedInfo?["CFBundleName"] as? String)
      ?? (info?["CFBundleDisplayName"] as? String)
      ?? (info?["CFBundleName"] as? String)
      ?? publicURL.deletingPathExtension().lastPathComponent

    let version =
      (info?["CFBundleShortVersionString"] as? String)
      ?? (info?["CFBundleVersion"] as? String)
    var keywords = [publicURL.deletingPathExtension().lastPathComponent]
    if displayName != publicURL.deletingPathExtension().lastPathComponent {
      keywords.append(publicURL.deletingPathExtension().lastPathComponent)
    }

    return ApplicationRecord(
      displayName: displayName,
      bundleIdentifier: bundle.bundleIdentifier,
      bundleURL: publicURL,
      version: version,
      keywords: keywords
    )
  }

  private func deduplicate(_ applications: [ApplicationRecord]) -> [ApplicationRecord] {
    var seenResolvedPaths = Set<String>()
    var seenBundleIdentifiers = Set<String>()
    var result: [ApplicationRecord] = []

    for application in applications {
      let path = application.bundleURL.resolvingSymlinksInPath().standardizedFileURL.path
      guard seenResolvedPaths.insert(path).inserted else { continue }
      if let bundleIdentifier = application.bundleIdentifier {
        guard seenBundleIdentifiers.insert(bundleIdentifier).inserted else { continue }
      }
      result.append(application)
    }
    return result
  }

  private func persist(_ applications: [ApplicationRecord]) {
    let snapshot = ApplicationIndexSnapshot(applications: applications)
    guard let data = try? JSONEncoder.hankSnapshotEncoder.encode(snapshot) else { return }
    do {
      try fileManager.createDirectory(
        at: snapshotURL.deletingLastPathComponent(),
        withIntermediateDirectories: true
      )
      try data.write(to: snapshotURL, options: .atomic)
    } catch {
      // A cache write must never prevent search from working.
    }
  }
}

extension JSONEncoder {
  fileprivate static var hankSnapshotEncoder: JSONEncoder {
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .millisecondsSince1970
    encoder.outputFormatting = [.sortedKeys]
    return encoder
  }
}

extension JSONDecoder {
  fileprivate static var hankSnapshotDecoder: JSONDecoder {
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .millisecondsSince1970
    return decoder
  }
}
