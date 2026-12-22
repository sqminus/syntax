import Foundation

enum LocalVaultFolder {
  static let baseName = "Syntax"

  static func documentsDirectory(_ fileManager: FileManager = .default) -> URL {
    fileManager.urls(for: .documentDirectory, in: .userDomainMask).first
      ?? fileManager.temporaryDirectory
  }

  static func createNext(
    in documents: URL? = nil,
    fileManager: FileManager = .default
  ) throws -> URL {
    let root = documents ?? documentsDirectory(fileManager)
    let url = try availableURL(in: root, fileManager: fileManager)
    try fileManager.createDirectory(at: url, withIntermediateDirectories: false)
    return url
  }

  /// Security-scoped access returns false for a folder the app already owns,
  /// including its own iCloud container.
  static func grantsAccess(_ url: URL, securityScoped: Bool) -> Bool {
    securityScoped || isInAppContainer(url) || DefaultVaultFolder.isUbiquitous(url)
  }

  static func isInAppContainer(
    _ url: URL,
    fileManager: FileManager = .default
  ) -> Bool {
    guard let documents = fileManager.urls(for: .documentDirectory, in: .userDomainMask).first
    else {
      return false
    }
    return contains(documents.deletingLastPathComponent(), url)
  }

  /// Compares resolved paths, since a device reports the same folder under
  /// both `/var` and `/private/var`.
  static func contains(_ root: URL, _ url: URL) -> Bool {
    let base = root.resolvingSymlinksInPath().standardizedFileURL.path
    let path = url.resolvingSymlinksInPath().standardizedFileURL.path
    if path == base { return true }
    let prefix = base.hasSuffix("/") ? base : base + "/"
    return path.hasPrefix(prefix)
  }

  /// An earlier test can leave a bookmark. The empty chooser has to stay empty.
  static func discardSavedBookmarkIfRequested() {
    #if DEBUG
      let freshChooser = ProcessInfo.processInfo.environment["SYNTAX_FRESH_CHOOSER"] == "1"
      let fixtureHistory = HistoryLaunch.opensFixtureHistory
      if freshChooser || EmptyVaultLaunch.isEnabled || fixtureHistory {
        UserDefaultsVaultBookmarkPersistence().clear()
      }
    #endif
  }

  private static func availableURL(
    in documents: URL,
    fileManager: FileManager
  ) throws -> URL {
    for index in 1...999 {
      let name = index == 1 ? baseName : "\(baseName) \(index)"
      let url = documents.appending(path: name, directoryHint: .isDirectory)
      if !fileManager.fileExists(atPath: url.path) { return url }
    }
    throw CocoaError(.fileWriteFileExists)
  }
}

extension VaultAccessStore {
  /// Opens `Syntax` in Documents, creating it only when missing, so an
  /// earlier vault there keeps every workout.
  func createVaultOnDevice(in documents: URL? = nil) {
    let parent = documents ?? LocalVaultFolder.documentsDirectory()
    let root = parent.appending(path: DefaultVaultFolder.name, directoryHint: .isDirectory)
    guard let prepared = try? DefaultVaultFolder.prepare(root) else {
      noteFolderAccessFailure()
      return
    }
    pendingAccess = Task { await self.openContainer(prepared) }
  }
}
