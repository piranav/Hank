import AppKit
import Foundation

@MainActor
final class FileSearchAccessManager {
  enum InitialAccessChoice {
    case fullDiskAccess
    case selectedLocations
    case deferred
  }

  private enum Key {
    static let folderBookmarks = "files.searchFolderBookmarks"
    static let legacyFolderBookmark = "files.searchFolderBookmark"
  }

  private enum PickerKind: Equatable {
    case folders
    case externalDrives

    var title: String {
      switch self {
      case .folders: "Choose Folders for Hank to Search"
      case .externalDrives: "Choose External Drives for Hank to Search"
      }
    }

    var message: String {
      switch self {
      case .folders:
        "Select Desktop, Documents, and Downloads (hold Command for multiple selection), or select a specific folder."
      case .externalDrives:
        "Select each mounted drive itself. Hold Command to grant more than one drive at a time."
      }
    }

    var initialDirectory: URL {
      switch self {
      case .folders: FileManager.default.homeDirectoryForCurrentUser
      case .externalDrives: URL(filePath: "/Volumes", directoryHint: .isDirectory)
      }
    }
  }

  private struct AccessToken {
    let bookmark: Data
    let url: URL
    let isSecurityScopeActive: Bool
  }

  private let defaults: UserDefaults
  private var accessTokens: [AccessToken] = []
  private(set) var unavailableLocationCount = 0

  init(defaults: UserDefaults = .standard) {
    self.defaults = defaults
    restoreBookmarks()
  }

  deinit {
    for token in accessTokens where token.isSecurityScopeActive {
      token.url.stopAccessingSecurityScopedResource()
    }
  }

  /// Explicit, verified roots used by the direct-search fallback. Container selections are
  /// excluded because macOS can allow a parent while denying protected folders beneath it.
  var searchRoots: [URL] {
    Self.deduplicated(
      accessTokens.map(\.url).filter {
        !Self.isUnusableContainer($0) && Self.canReadDirectory($0)
      }
    )
  }

  var searchLocationPaths: [String] {
    searchRoots.map(\.path).sorted(by: { $0.localizedStandardCompare($1) == .orderedAscending })
  }

  var hasEffectiveFolderAccess: Bool {
    !searchRoots.isEmpty
  }

  /// Re-resolves saved bookmarks. This is called when removable volumes mount or unmount.
  func refresh() {
    restoreBookmarks()
  }

  /// One-time onboarding. Full Disk Access is the primary path; selecting individual
  /// locations remains available as a privacy-conscious alternative.
  func requestInitialAccessSetup() -> InitialAccessChoice {
    NSApp.activate()
    let explanation = NSAlert()
    explanation.alertStyle = .informational
    explanation.messageText = "Let Hank Search Everything"
    explanation.informativeText =
      "Full Disk Access lets Hank search your Mac and connected drives without approving folders one by one. Hank will open the correct System Settings page and prepare a Finder window with this app selected. Click +, add Hank, and turn it on."
    explanation.addButton(withTitle: "Enable Full Disk Access…")
    explanation.addButton(withTitle: "Choose Specific Locations…")
    explanation.addButton(withTitle: "Not Now")
    switch explanation.runModal() {
    case .alertFirstButtonReturn:
      openFullDiskAccessSettings()
      return .fullDiskAccess
    case .alertSecondButtonReturn:
      manageSelectedLocations()
      return .selectedLocations
    default:
      return .deferred
    }
  }

  private func manageSelectedLocations() {
    while true {
      let manager = NSAlert()
      manager.alertStyle = .informational
      manager.messageText = "Add Search Locations"
      let accessible = searchLocationPaths
      if accessible.isEmpty {
        manager.informativeText = "No search locations have been added yet."
      } else {
        manager.informativeText =
          "Hank currently has access to \(accessible.count) location\(accessible.count == 1 ? "" : "s"). You can add more now or later in Settings → Advanced."
      }
      manager.addButton(withTitle: "Add Folders…")
      manager.addButton(withTitle: "Add External Drive…")
      manager.addButton(withTitle: "Done")
      switch manager.runModal() {
      case .alertFirstButtonReturn:
        _ = chooseLocations(kind: .folders)
      case .alertSecondButtonReturn:
        _ = chooseLocations(kind: .externalDrives)
      default:
        return
      }
    }
  }

  /// JIT access flow used when file search is invoked without any usable saved root.
  func requestFolderAccess() -> Bool {
    NSApp.activate()
    let explanation = NSAlert()
    explanation.alertStyle = .informational
    explanation.messageText = "Choose the Folders Hank May Search"
    explanation.informativeText =
      "macOS protects Desktop, Documents, and Downloads separately. Select those folder icons themselves—not your home folder. Hold Command to select more than one folder."
    explanation.addButton(withTitle: "Choose Folders…")
    explanation.addButton(withTitle: "Not Now")
    guard explanation.runModal() == .alertFirstButtonReturn else { return false }
    return chooseLocations(kind: .folders)
  }

  func addFolders() -> Bool {
    chooseLocations(kind: .folders)
  }

  func addExternalDrives() -> Bool {
    chooseLocations(kind: .externalDrives)
  }

  func removeLocation(path: String) {
    let normalizedPath = URL(filePath: path).resolvingSymlinksInPath().standardizedFileURL.path
    let bookmarksToRemove = Set(
      accessTokens.filter { $0.url.path == normalizedPath }.map(\.bookmark)
    )
    guard !bookmarksToRemove.isEmpty else { return }
    persist(bookmarks: storedBookmarks.filter { !bookmarksToRemove.contains($0) })
    restoreBookmarks()
  }

  func removeAllLocations() {
    stopAccessingTokens()
    accessTokens.removeAll()
    unavailableLocationCount = 0
    defaults.removeObject(forKey: Key.folderBookmarks)
    defaults.removeObject(forKey: Key.legacyFolderBookmark)
  }

  private func chooseLocations(kind: PickerKind) -> Bool {
    while true {
      let panel = NSOpenPanel()
      panel.title = kind.title
      panel.message = kind.message
      panel.prompt = "Allow Access"
      panel.directoryURL = kind.initialDirectory
      panel.canChooseFiles = false
      panel.canChooseDirectories = true
      panel.allowsMultipleSelection = true
      panel.canCreateDirectories = false
      panel.resolvesAliases = true
      guard panel.runModal() == .OK else { return false }

      let selectedURLs = Self.deduplicated(panel.urls)
      guard !selectedURLs.isEmpty else { return false }
      let selectedPaths = Set(selectedURLs.map(\.path))

      var bookmarks = storedBookmarks.filter { bookmark in
        !accessTokens.contains {
          $0.bookmark == bookmark && selectedPaths.contains($0.url.path)
        }
      }
      for url in selectedURLs {
        do {
          bookmarks.append(
            try url.bookmarkData(
              options: .withSecurityScope,
              includingResourceValuesForKeys: nil,
              relativeTo: nil
            ))
        } catch {
          presentBookmarkError(error)
        }
      }
      persist(bookmarks: bookmarks)
      restoreBookmarks()

      let grantedPaths = Set(searchRoots.map(\.path))
      if !selectedPaths.isDisjoint(with: grantedPaths) {
        return true
      }

      let invalidSelection = NSAlert()
      invalidSelection.alertStyle = .warning
      invalidSelection.messageText = "Select the Folder or Drive Itself"
      invalidSelection.informativeText =
        kind == .folders
        ? "Selecting your home folder does not include its protected Desktop, Documents, and Downloads folders. Select one or more of those folder icons directly."
        : "Selecting the Volumes container does not grant its mounted drives. Select the external drive icon itself."
      invalidSelection.addButton(withTitle: "Choose Again")
      invalidSelection.addButton(withTitle: "Cancel")
      guard invalidSelection.runModal() == .alertFirstButtonReturn else { return false }
    }
  }

  private var storedBookmarks: [Data] {
    defaults.array(forKey: Key.folderBookmarks) as? [Data] ?? []
  }

  private func restoreBookmarks() {
    stopAccessingTokens()
    accessTokens.removeAll()

    var bookmarks = storedBookmarks
    if let legacyBookmark = defaults.data(forKey: Key.legacyFolderBookmark) {
      bookmarks.append(legacyBookmark)
      defaults.removeObject(forKey: Key.legacyFolderBookmark)
    }

    var retainedBookmarks: [Data] = []
    var unavailableCount = 0
    for bookmark in bookmarks {
      do {
        var isStale = false
        let url = try URL(
          resolvingBookmarkData: bookmark,
          options: [.withSecurityScope, .withoutUI],
          relativeTo: nil,
          bookmarkDataIsStale: &isStale
        ).resolvingSymlinksInPath().standardizedFileURL
        let isActive = url.startAccessingSecurityScopedResource()
        let retainedBookmark: Data
        if isStale {
          retainedBookmark =
            (try? url.bookmarkData(
              options: .withSecurityScope,
              includingResourceValuesForKeys: nil,
              relativeTo: nil
            )) ?? bookmark
        } else {
          retainedBookmark = bookmark
        }
        retainedBookmarks.append(retainedBookmark)
        accessTokens.append(
          AccessToken(
            bookmark: retainedBookmark,
            url: url,
            isSecurityScopeActive: isActive
          ))
        if !Self.isUnusableContainer(url), !Self.canReadDirectory(url) {
          unavailableCount += 1
        }
      } catch {
        // A removable volume can be temporarily unavailable. Keep its bookmark so it can
        // resolve again after the drive is reconnected.
        retainedBookmarks.append(bookmark)
        unavailableCount += 1
      }
    }
    unavailableLocationCount = unavailableCount
    persist(bookmarks: retainedBookmarks)
  }

  private func persist(bookmarks: [Data]) {
    var seen = Set<Data>()
    defaults.set(bookmarks.filter { seen.insert($0).inserted }, forKey: Key.folderBookmarks)
  }

  private func stopAccessingTokens() {
    for token in accessTokens where token.isSecurityScopeActive {
      token.url.stopAccessingSecurityScopedResource()
    }
  }

  private func presentBookmarkError(_ error: Error) {
    let alert = NSAlert(error: error)
    alert.messageText = "Hank could not save access to that location"
    alert.runModal()
  }

  private func openFullDiskAccessSettings() {
    guard
      let url = URL(
        string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")
    else { return }
    NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
      NSWorkspace.shared.open(url)
    }
  }

  private static func isUnusableContainer(_ url: URL) -> Bool {
    let normalized = url.resolvingSymlinksInPath().standardizedFileURL
    let home = FileManager.default.homeDirectoryForCurrentUser
      .resolvingSymlinksInPath().standardizedFileURL
    let volumes = URL(filePath: "/Volumes", directoryHint: .isDirectory)
      .resolvingSymlinksInPath().standardizedFileURL
    return normalized == home || normalized == volumes
  }

  private static func canReadDirectory(_ url: URL) -> Bool {
    do {
      _ = try FileManager.default.contentsOfDirectory(
        at: url,
        includingPropertiesForKeys: nil,
        options: [.skipsHiddenFiles]
      )
      return true
    } catch {
      return false
    }
  }

  private static func deduplicated(_ urls: [URL]) -> [URL] {
    var seen = Set<String>()
    return urls.compactMap { url in
      let resolved = url.resolvingSymlinksInPath().standardizedFileURL
      guard seen.insert(resolved.path).inserted else { return nil }
      return resolved
    }
  }
}
