import Foundation

struct WorkoutScanSource: Sendable {
  let list: @Sendable (URL) throws -> [VaultWorkoutFile]
  let read: @Sendable (URL) throws -> HistoryWorkout
  let draft: @Sendable () -> WorkoutDraftMarker?

  static let live = Self(
    list: { try VaultHistoryReader.files(in: $0) },
    read: { try VaultHistoryReader.readWorkout($0) },
    draft: { VaultHistoryReader.localDraft() })
}

struct WorkoutDraftMarker: Sendable {
  let path: String
  var modified: Date?

  func matches(_ file: VaultWorkoutFile) -> Bool {
    path == "workouts/\(file.name)"
  }

  func canSkip(_ file: VaultWorkoutFile) -> Bool {
    guard matches(file) else { return false }
    // A save may have completed just before the app stopped, leaving an old marker.
    guard let modified, let version = file.version else { return modified == nil }
    return version.modified < modified
  }
}

struct CachedWorkoutFile: Sendable {
  let version: WorkoutFileVersion?
  let workout: HistoryWorkout
}

/// Publishes an interim snapshot and the entries read so far.
typealias WorkoutScanProgress =
  @Sendable (VaultWorkoutSnapshot, [String: CachedWorkoutFile]) async -> Void

struct WorkoutScanRequest: Sendable {
  let root: URL
  let source: WorkoutScanSource
  var previous: [String: CachedWorkoutFile]
  var snapshot: VaultWorkoutSnapshot?
  let invalidated: Set<String>
  let deleted: Set<String>
  let ignoringDraft: String?

  /// A first scan of a large vault publishes its newest workouts before reading the rest.
  var progressive: Bool { snapshot == nil && previous.isEmpty }
}

struct WorkoutScanResult: Sendable {
  static let progressiveThreshold = 30
  static let earlyReadCount = 25

  let cache: [String: CachedWorkoutFile]
  let updated: VaultWorkoutSnapshot?
  let cloudPendingFiles: [String]
  let listedCount: Int
  /// Whether the cache differs from the one the scan started with.
  let cacheChanged: Bool

  static func scan(
    files: [VaultWorkoutFile], request: WorkoutScanRequest, early: WorkoutScanProgress? = nil
  ) async throws -> Self {
    let root = request.root
    let scoped = root.startAccessingSecurityScopedResource()
    defer { if scoped { root.stopAccessingSecurityScopedResource() } }
    let localDraft = request.source.draft()
    let draft = localDraft?.path == request.ignoringDraft ? nil : localDraft
    var state = ScanState(changed: request.snapshot == nil)
    let progressive = request.progressive && files.count > progressiveThreshold
    var early = progressive ? early : nil
    for file in progressive ? files.sorted(by: { $0.name > $1.name }) : files {
      guard !Task.isCancelled else { throw CancellationError() }
      guard !request.deleted.contains(file.name) else { continue }
      state.listed += 1
      process(file, request: request, draft: draft, state: &state)
      if let publish = early, state.reads >= earlyReadCount {
        early = nil
        await publish(VaultWorkoutSnapshot(state.workouts), state.cache)
      }
    }
    try Task.checkCancellation()
    let updated =
      state.changed || visibilityChanged(state.workouts, comparedTo: request.snapshot)
      ? VaultWorkoutSnapshot(state.workouts) : nil
    return Self(
      cache: state.cache, updated: updated, cloudPendingFiles: state.pending.sorted(by: >),
      listedCount: state.listed,
      cacheChanged: state.reads > 0 || state.cache.count != request.previous.count)
  }

  private struct ScanState {
    var cache: [String: CachedWorkoutFile] = [:]
    var workouts: [HistoryWorkout] = []
    var pending: [String] = []
    var changed: Bool
    var listed = 0
    var reads = 0
  }

  private static func process(
    _ file: VaultWorkoutFile, request: WorkoutScanRequest, draft: WorkoutDraftMarker?,
    state: inout ScanState
  ) {
    let name = file.name
    let previous = request.previous[name]
    let reusable = reusableEntry(previous, file: file, invalidated: request.invalidated)
    let isDraft = draft?.matches(file) == true
    if file.cloudPending {
      if let reusable {
        record(reusable, name: name, isDraft: isDraft, state: &state)
      } else if !isDraft {
        state.pending.append(name)
      }
      return
    }
    guard draft?.canSkip(file) != true || previous?.workout.status == "finished" else { return }
    let entry = reusable ?? read(file, source: request.source)
    if reusable == nil {
      state.reads += 1
      if let prior = request.snapshot?.workouts[name], prior != entry.workout {
        state.changed = true
      }
    }
    record(entry, name: name, isDraft: isDraft, state: &state)
  }

  private static func record(
    _ entry: CachedWorkoutFile, name: String, isDraft: Bool, state: inout ScanState
  ) {
    state.cache[name] = entry
    if isVisible(entry.workout, draft: isDraft) { state.workouts.append(entry.workout) }
  }

  private static func visibilityChanged(
    _ workouts: [HistoryWorkout], comparedTo snapshot: VaultWorkoutSnapshot?
  ) -> Bool {
    workouts.count != snapshot?.workouts.count
      || workouts.contains { snapshot?.workouts[$0.fileName] == nil }
  }

  private static func reusableEntry(
    _ prior: CachedWorkoutFile?, file: VaultWorkoutFile, invalidated: Set<String>
  ) -> CachedWorkoutFile? {
    guard let version = file.version, let prior, prior.version?.admits(version) == true,
      !invalidated.contains(file.name)
    else { return nil }
    // Keep the listing's identifiers once a live scan has seen the file.
    return CachedWorkoutFile(version: version, workout: prior.workout)
  }

  static func isVisible(_ workout: HistoryWorkout, draft: Bool) -> Bool {
    workout.status != "in-progress" && (!draft || workout.status == "finished")
  }

  private static func read(_ file: VaultWorkoutFile, source: WorkoutScanSource) -> CachedWorkoutFile
  {
    do {
      return CachedWorkoutFile(version: file.version, workout: try source.read(file.url))
    } catch {
      // A provider or a concurrent replacement may make this read transiently fail.
      return CachedWorkoutFile(
        version: nil, workout: HistoryWorkout(fileName: file.name, document: .unreadable))
    }
  }
}
