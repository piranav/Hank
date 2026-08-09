import Foundation

public struct HankPaths: Hashable, Sendable {
  public let applicationSupport: URL
  public let caches: URL
  public let logs: URL

  public init(
    applicationSupport: URL,
    caches: URL,
    logs: URL
  ) {
    self.applicationSupport = applicationSupport
    self.caches = caches
    self.logs = logs
  }

  public static func live(fileManager: FileManager = .default) throws -> HankPaths {
    let supportRoot = try fileManager.url(
      for: .applicationSupportDirectory,
      in: .userDomainMask,
      appropriateFor: nil,
      create: true
    )
    let cacheRoot = try fileManager.url(
      for: .cachesDirectory,
      in: .userDomainMask,
      appropriateFor: nil,
      create: true
    )
    let paths = HankPaths(
      applicationSupport: supportRoot.appending(path: "Hank", directoryHint: .isDirectory),
      caches: cacheRoot.appending(path: "Hank", directoryHint: .isDirectory),
      logs:
        supportRoot
        .appending(path: "Hank", directoryHint: .isDirectory)
        .appending(path: "Logs", directoryHint: .isDirectory)
    )
    try paths.createDirectories(fileManager: fileManager)
    return paths
  }

  public func createDirectories(fileManager: FileManager = .default) throws {
    try fileManager.createDirectory(at: applicationSupport, withIntermediateDirectories: true)
    try fileManager.createDirectory(at: caches, withIntermediateDirectories: true)
    try fileManager.createDirectory(at: logs, withIntermediateDirectories: true)
    try fileManager.createDirectory(
      at: caches.appending(path: "AppIcons", directoryHint: .isDirectory),
      withIntermediateDirectories: true
    )
    try fileManager.createDirectory(
      at: clipboardImagesURL,
      withIntermediateDirectories: true
    )
    try fileManager.createDirectory(
      at: generatedDataURL,
      withIntermediateDirectories: true
    )
    try fileManager.createDirectory(
      at: aiAttachmentsURL,
      withIntermediateDirectories: true
    )
  }

  public var databaseURL: URL {
    applicationSupport.appending(path: "Hank.sqlite")
  }

  public var applicationIndexURL: URL {
    caches.appending(path: "ApplicationIndex.json")
  }

  public var iconCacheURL: URL {
    caches.appending(path: "AppIcons", directoryHint: .isDirectory)
  }

  public var clipboardImagesURL: URL {
    applicationSupport.appending(path: "Clipboard Images", directoryHint: .isDirectory)
  }

  public var generatedDataURL: URL {
    caches.appending(path: "Generated Data", directoryHint: .isDirectory)
  }

  public var aiAttachmentsURL: URL {
    applicationSupport.appending(path: "AI Attachments", directoryHint: .isDirectory)
  }

  public var currencyCacheURL: URL {
    caches.appending(path: "CurrencyRates.json")
  }

  public var picturesCaptureURL: URL {
    FileManager.default.homeDirectoryForCurrentUser
      .appending(path: "Pictures/Hank Captures", directoryHint: .isDirectory)
  }

  public var movieRecordingsURL: URL {
    FileManager.default.homeDirectoryForCurrentUser
      .appending(path: "Movies/Hank Recordings", directoryHint: .isDirectory)
  }

  public var audioRecordingsURL: URL {
    FileManager.default.homeDirectoryForCurrentUser
      .appending(path: "Music/Hank Recordings", directoryHint: .isDirectory)
  }
}
