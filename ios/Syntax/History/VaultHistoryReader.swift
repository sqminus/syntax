import Foundation

struct WorkoutFileVersion: Equatable, @unchecked Sendable {
  let modified: Date
  let size: Int
  // Foundation exposes opaque identifiers. Copy them before crossing executors.
  private let generation: NSObject?
  private let resource: NSObject?
  private let restored: Bool

  init(
    modified: Date, size: Int, generation: (any NSCopying)? = nil, resource: (any NSCopying)? = nil
  ) {
    self.modified = modified
    self.size = size
    self.generation = generation?.copy(with: nil) as? NSObject
    self.resource = resource?.copy(with: nil) as? NSObject
    restored = false
  }

  private init(restoredModified modified: Date, size: Int) {
    self.modified = modified
    self.size = size
    generation = nil
    resource = nil
    restored = true
  }

  /// A version read back from the disk cache; the opaque identifiers do not survive a relaunch.
  static func restored(modified: Date, size: Int) -> Self {
    Self(restoredModified: modified, size: size)
  }

  func admits(_ live: WorkoutFileVersion) -> Bool {
    guard restored else { return self == live }
    return modified == live.modified && size == live.size
  }
}

struct VaultWorkoutFile: Sendable {
  let url: URL
  let version: WorkoutFileVersion?
  let cloudPending: Bool

  var name: String { url.lastPathComponent }
}

/// Discovers metadata without opening workout contents.
enum VaultHistoryReader {
  static let keys: Set<URLResourceKey> = [
    .isRegularFileKey, .contentModificationDateKey, .fileSizeKey,
    .generationIdentifierKey, .fileResourceIdentifierKey, .ubiquitousItemDownloadingStatusKey,
  ]

  static func files(in root: URL) throws -> [VaultWorkoutFile] {
    let directory = root.appending(path: "workouts", directoryHint: .isDirectory)
    let files: [URL]
    do {
      files = try FileManager.default.contentsOfDirectory(
        at: directory, includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles])
    } catch let error as CocoaError
      where error.code == .fileNoSuchFile || error.code == .fileReadNoSuchFile
    {
      return []
    }
    return try files.compactMap { url in
      try Task.checkCancellation()
      guard VaultTrash.isListedWorkout(url.lastPathComponent),
        let values = try? url.resourceValues(forKeys: keys)
      else { return nil }
      let pending = values.ubiquitousItemDownloadingStatus == .notDownloaded
      guard values.isRegularFile == true || (pending && values.isRegularFile == nil) else {
        return nil
      }
      let version = values.contentModificationDate.flatMap { modified in
        values.fileSize.map { size in
          WorkoutFileVersion(
            modified: modified, size: size,
            generation: values.generationIdentifier, resource: values.fileResourceIdentifier)
        }
      }
      return VaultWorkoutFile(url: url, version: version, cloudPending: pending)
    }
  }

  static func localDraft() -> WorkoutDraftMarker? {
    let restore = SessionRestore(root: SessionRestore.defaultRoot())
    return try? restore.workoutDraftMarker()
  }

  static func loadVault(_ root: URL, limit: Int? = nil) throws -> [HistoryWorkout] {
    let draft = localDraft()
    let limit = limit.map { min(max($0, 1), IntentSummaries.maxRecentCount) }
    // Legacy headings and metadata can make an older filename rank first.
    let files = try files(in: root).sorted { $0.name > $1.name }
    var workouts: [HistoryWorkout] = []
    for file in files {
      try Task.checkCancellation()
      guard !file.cloudPending, draft?.canSkip(file) != true else { continue }
      let workout = readFile(file.url)
      guard workout.status != "in-progress",
        draft?.matches(file) != true || workout.status == "finished"
      else { continue }
      workouts.append(workout)
      if let limit, workouts.count >= 2 * limit {
        workouts = Array(HistoryListModel.ordered(workouts).prefix(limit))
      }
    }
    guard let limit else { return workouts }
    return Array(HistoryListModel.ordered(workouts).prefix(limit))
  }

  static func load(files: [URL]) -> [HistoryWorkout] {
    files.map(readFile)
  }

  static func readFile(_ url: URL) -> HistoryWorkout {
    let name = url.lastPathComponent
    return (try? readWorkout(url)) ?? HistoryWorkout(fileName: name, document: .unreadable)
  }

  static func readWorkout(
    _ url: URL, parse: (String) throws -> DocumentView = WorkoutDocuments.parse
  ) throws -> HistoryWorkout {
    let data = try Data(contentsOf: url)
    return workout(named: url.lastPathComponent, data: data, parse: parse)
  }

  static func workout(
    named name: String, data: Data, parse: (String) throws -> DocumentView = WorkoutDocuments.parse
  ) -> HistoryWorkout {
    let document: HistoryDocument
    if let text = String(data: data, encoding: .utf8), let parsed = try? parse(text) {
      document = .parsed(parsed)
    } else {
      document = .unreadable
    }
    return HistoryWorkout(fileName: name, document: document)
  }
}
