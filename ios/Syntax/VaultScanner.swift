import Foundation

enum VaultScanner {
  static func inspect(_ root: URL, workoutCount: Int? = nil) throws -> VaultSummary {
    let fileManager = FileManager.default
    let workouts =
      try workoutCount
      ?? countFiles(
        in: root.appending(path: "workouts"),
        suffix: ".workout.md",
        using: fileManager
      )
    let routineNames = try routineNames(in: root, using: fileManager)
    let hasConfig = try itemExists(
      at: root.appending(path: ".syntax/config.yaml"), using: fileManager)
    let hasPreferences = try itemExists(
      at: root.appending(path: "preferences.md"), using: fileManager)

    return VaultSummary(
      workoutCount: workouts,
      planCount: routineNames.count,
      hasSettings: hasConfig || hasPreferences,
      routineNames: routineNames
    )
  }

  private static func routineNames(
    in root: URL,
    using fileManager: FileManager
  ) throws -> [String] {
    let directory = root.appending(path: "programs")
    let files: [URL]
    do {
      files = try fileManager.contentsOfDirectory(
        at: directory,
        includingPropertiesForKeys: [.isRegularFileKey],
        options: [.skipsHiddenFiles]
      )
    } catch let error where isMissingFile(error) {
      return []
    }
    let names = files.compactMap { url -> String? in
      let filename = url.lastPathComponent
      guard filename.hasSuffix(".md") else { return nil }
      guard (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else {
        return nil
      }
      let name = String(filename.dropLast(".md".count))
      guard !name.isEmpty else { return nil }
      return name
    }
    return names.sorted()
  }

  private static func countFiles(
    in directory: URL,
    suffix: String,
    using fileManager: FileManager
  ) throws -> Int {
    let files: [URL]
    do {
      files = try fileManager.contentsOfDirectory(
        at: directory,
        includingPropertiesForKeys: [.isRegularFileKey],
        options: [.skipsHiddenFiles]
      )
    } catch let error where isMissingFile(error) {
      return 0
    }
    return files.filter { url in
      guard url.lastPathComponent.hasSuffix(suffix) else { return false }
      return (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true
    }.count
  }

  private static func itemExists(at url: URL, using fileManager: FileManager) throws -> Bool {
    do {
      _ = try fileManager.attributesOfItem(atPath: url.path)
      return true
    } catch let error where isMissingFile(error) {
      return false
    }
  }

  private static func isMissingFile(_ error: Error) -> Bool {
    guard let cocoaError = error as? CocoaError else { return false }
    return cocoaError.code == .fileNoSuchFile || cocoaError.code == .fileReadNoSuchFile
  }
}
