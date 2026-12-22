import Foundation

/// Per-vault parsed workouts kept in `Library/Caches` so a cold launch skips re-reading the vault.
struct WorkoutDiskCache: Sendable {
  let load: @Sendable (URL) -> [String: CachedWorkoutFile]?
  let save: @Sendable (URL, [String: CachedWorkoutFile]) -> Void

  static let disabled = Self(load: { _ in nil }, save: { _, _ in })

  static let live = directory(
    URL.cachesDirectory.appending(path: "VaultWorkoutIndex", directoryHint: .isDirectory))

  static func directory(_ directory: URL) -> Self {
    Self(
      load: { root in
        guard let data = try? Data(contentsOf: fileURL(for: root, in: directory)) else {
          return nil
        }
        return WorkoutCacheFile.decode(data, root: root)
      },
      save: { root, cache in
        guard let data = WorkoutCacheFile.encode(cache, root: root) else { return }
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? data.write(to: fileURL(for: root, in: directory), options: .atomic)
      })
  }

  static func fileURL(for root: URL, in directory: URL) -> URL {
    let key = FileDigest.sha256(Data(rootKey(root).utf8))
    return directory.appending(path: "\(key).json")
  }

  static func rootKey(_ root: URL) -> String { root.standardizedFileURL.path }

  /// Restores visible workouts with the same in-progress and local-draft rules as a scan.
  func restore(
    root: URL, source: WorkoutScanSource, ignoringDraft: String?
  ) -> (cache: [String: CachedWorkoutFile], snapshot: VaultWorkoutSnapshot)? {
    guard let cache = load(root), !cache.isEmpty else { return nil }
    let localDraft = source.draft()
    let draftPath = localDraft?.path == ignoringDraft ? nil : localDraft?.path
    let workouts = cache.compactMap { name, entry in
      WorkoutScanResult.isVisible(entry.workout, draft: draftPath == "workouts/\(name)")
        ? entry.workout : nil
    }
    return (cache, VaultWorkoutSnapshot(workouts))
  }
}

struct WorkoutCacheFile: Codable {
  static let currentSchema = 1

  let schema: Int
  let root: String
  let entries: [Entry]

  struct Entry: Codable {
    let name: String
    let modified: Date
    let size: Int
    /// `nil` records a file that was read but could not be parsed.
    let document: CachedDocument?
  }

  static func encode(_ cache: [String: CachedWorkoutFile], root: URL) -> Data? {
    let entries = cache.sorted { $0.key < $1.key }.compactMap { name, entry -> Entry? in
      // An entry without a version came from a failed read and must be retried.
      guard let version = entry.version else { return nil }
      return Entry(
        name: name, modified: version.modified, size: version.size,
        document: entry.workout.parsed.map(CachedDocument.init))
    }
    let file = Self(
      schema: currentSchema, root: WorkoutDiskCache.rootKey(root), entries: entries)
    return try? JSONEncoder().encode(file)
  }

  static func decode(_ data: Data, root: URL) -> [String: CachedWorkoutFile]? {
    guard let file = try? JSONDecoder().decode(Self.self, from: data),
      file.schema == currentSchema, file.root == WorkoutDiskCache.rootKey(root)
    else { return nil }
    var cache: [String: CachedWorkoutFile] = [:]
    cache.reserveCapacity(file.entries.count)
    for entry in file.entries {
      let document: HistoryDocument = entry.document.map { .parsed($0.value) } ?? .unreadable
      cache[entry.name] = CachedWorkoutFile(
        version: .restored(modified: entry.modified, size: entry.size),
        workout: HistoryWorkout(fileName: entry.name, document: document))
    }
    return cache
  }
}
