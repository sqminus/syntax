import Foundation

/// The folder a first launch opens when no vault has been chosen yet.
enum DefaultVaultFolder {
  static let name = "Syntax"
  static let subfolders = ["workouts", "programs"]

  /// Prefers iCloud Drive so workouts follow the person to other devices.
  /// Without an iCloud account or container, the folder lives in Documents,
  /// which the Files app shows under On My iPhone.
  static func resolve(fileManager: FileManager = .default) throws -> URL {
    try resolve(
      localDocuments: LocalVaultFolder.documentsDirectory(fileManager),
      cloudDocuments: iCloudDocuments(fileManager), fileManager: fileManager)
  }

  static func resolve(
    localDocuments: URL, cloudDocuments: URL?, fileManager: FileManager = .default
  ) throws -> URL {
    let local = localDocuments.appending(path: name, directoryHint: .isDirectory)
    guard let cloud = cloudDocuments?.appending(path: name, directoryHint: .isDirectory) else {
      return try prepare(local, fileManager)
    }
    let keepLocal = hasWorkouts(in: local, fileManager) && !hasWorkouts(in: cloud, fileManager)
    return try prepare(keepLocal ? local : cloud, fileManager)
  }

  private static func hasWorkouts(in root: URL, _ fileManager: FileManager) -> Bool {
    let workouts = root.appending(path: "workouts", directoryHint: .isDirectory)
    let files = try? fileManager.contentsOfDirectory(
      at: workouts, includingPropertiesForKeys: [.isRegularFileKey], options: [])
    return files?.contains { url in
      let name = url.lastPathComponent
      return !VaultTrash.isTrashed(name)
        && (name.hasSuffix(".workout.md") || name.hasSuffix(".workout.md.icloud"))
        && (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true
    } == true
  }

  /// Creates only missing folders, so an existing vault keeps every byte.
  static func prepare(_ root: URL, _ fileManager: FileManager = .default) throws -> URL {
    for folder in subfolders {
      let url = root.appending(path: folder, directoryHint: .isDirectory)
      try fileManager.createDirectory(at: url, withIntermediateDirectories: true)
    }
    return root
  }

  /// True for the app's Documents and its own iCloud container, which never
  /// need a security-scoped grant.
  static func isAppOwned(_ url: URL, fileManager: FileManager = .default) -> Bool {
    if LocalVaultFolder.isInAppContainer(url, fileManager: fileManager) { return true }
    guard fileManager.ubiquityIdentityToken != nil,
      let container = fileManager.url(forUbiquityContainerIdentifier: nil)
    else { return false }
    return LocalVaultFolder.contains(container, url)
  }

  /// The folder `resolve` picks, which Syntax created itself and so needs no
  /// note about a missing settings file.
  static func isDefault(_ url: URL, fileManager: FileManager = .default) -> Bool {
    let parents = [iCloudDocuments(fileManager), LocalVaultFolder.documentsDirectory(fileManager)]
    return parents.compactMap { $0 }.contains { parent in
      let root = parent.appending(path: name, directoryHint: .isDirectory)
      return root.resolvingSymlinksInPath().standardizedFileURL.path
        == url.resolvingSymlinksInPath().standardizedFileURL.path
    }
  }

  static func isUbiquitous(_ url: URL, fileManager: FileManager = .default) -> Bool {
    fileManager.isUbiquitousItem(at: url)
  }

  /// Launches that test the chooser or a fixture vault must not get a default.
  static var opensOnFreshLaunch: Bool {
    #if DEBUG
      let environment = ProcessInfo.processInfo.environment
      if environment["SYNTAX_FRESH_CHOOSER"] == "1" { return false }
      if EmptyVaultLaunch.isEnabled || HistoryLaunch.opensFixtureHistory { return false }
      if environment["SYNTAX_NO_DEFAULT_VAULT"] == "1" { return false }
    #endif
    return true
  }

  private static func iCloudDocuments(_ fileManager: FileManager) -> URL? {
    guard fileManager.ubiquityIdentityToken != nil,
      let container = fileManager.url(forUbiquityContainerIdentifier: nil)
    else { return nil }
    return container.appending(path: "Documents", directoryHint: .isDirectory)
  }
}
