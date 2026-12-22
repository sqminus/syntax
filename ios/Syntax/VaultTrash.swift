import Foundation

/// Deleted workouts move to `workouts/.trash-<file>` so a mistaken delete stays recoverable
/// from Files, matching the Android app. Dotfiles are never listed as workouts.
enum VaultTrash {
  static let prefix = ".trash-"
  static let workoutSuffix = ".workout.md"

  /// iCloud placeholders add their own leading dot, so `..trash-…` counts as trashed too.
  static func isTrashed(_ fileName: String) -> Bool {
    fileName.hasPrefix(prefix) || fileName.hasPrefix("." + prefix)
  }

  static func isListedWorkout(_ fileName: String) -> Bool {
    fileName.hasSuffix(workoutSuffix) && !fileName.hasPrefix(".")
  }

  /// Workouts are moved aside; any other vault file is removed outright.
  static func retire(_ url: URL, fileManager: FileManager = .default) throws {
    guard keepsCopy(of: url) else {
      try fileManager.removeItem(at: url)
      return
    }
    try fileManager.moveItem(at: url, to: destination(for: url, fileManager: fileManager))
  }

  static func keepsCopy(of url: URL) -> Bool {
    url.deletingLastPathComponent().lastPathComponent == "workouts"
      && isListedWorkout(url.lastPathComponent)
  }

  static func destination(for url: URL, fileManager: FileManager = .default) -> URL {
    let folder = url.deletingLastPathComponent()
    let name = url.lastPathComponent
    var candidate = folder.appending(path: prefix + name)
    let stem = String(name.dropLast(workoutSuffix.count))
    var attempt = 2
    while fileManager.fileExists(atPath: candidate.path) {
      candidate = folder.appending(path: "\(prefix)\(stem)-\(attempt)\(workoutSuffix)")
      attempt += 1
    }
    return candidate
  }
}
