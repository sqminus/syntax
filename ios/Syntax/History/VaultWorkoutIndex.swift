import Foundation
import Observation

/// Owns one vault selection and one in-flight refresh for all tab consumers.
@MainActor @Observable
final class VaultWorkoutIndex {
  private(set) var root: URL?
  private(set) var snapshot: VaultWorkoutSnapshot?
  private(set) var cloudPendingFiles: [String] = []
  var cloudPendingCount: Int { cloudPendingFiles.count }
  static weak var appIndex: VaultWorkoutIndex?
  private(set) var failed = false
  let exercises = ExerciseHistoryIndex()

  @ObservationIgnored private var listedCount: Int?
  @ObservationIgnored private var cache: [String: CachedWorkoutFile] = [:]
  @ObservationIgnored private var flight: Task<Void, Never>?
  @ObservationIgnored private var listing: Task<[VaultWorkoutFile], Error>?
  @ObservationIgnored private var scan: Task<WorkoutScanResult, Error>?
  @ObservationIgnored private var snapshotUpdate: Task<Void, Never>?
  @ObservationIgnored private var pendingWorkouts: [String: HistoryWorkout]?
  @ObservationIgnored private var generation = 0
  @ObservationIgnored private var finishedPath: String?
  @ObservationIgnored private var invalidated = Set<String>()
  @ObservationIgnored private var deleted = Set<String>()
  @ObservationIgnored private var saving: Task<Void, Never>?
  @ObservationIgnored private let source: WorkoutScanSource
  @ObservationIgnored private let diskCache: WorkoutDiskCache

  private(set) var sessionID = 0

  init(source: WorkoutScanSource = .live, diskCache: WorkoutDiskCache = .disabled) {
    self.source = source
    self.diskCache = diskCache
  }

  /// The workout file count from the last finished listing, without starting one.
  var knownWorkoutCount: Int? { listedCount }

  static func recentFromApp(root: URL, limit: Int) async -> [HistoryWorkout]? {
    guard let index = appIndex,
      index.root?.standardizedFileURL.path == root.standardizedFileURL.path
    else {
      return nil
    }
    let session = index.sessionID
    await index.refresh()
    guard session == index.sessionID, !index.failed, let snapshot = index.snapshot else {
      return nil
    }
    return Array(snapshot.ordered.prefix(limit))
  }

  func select(_ root: URL?) {
    cancelScan()
    snapshotUpdate?.cancel()
    snapshotUpdate = nil
    pendingWorkouts = nil
    sessionID += 1
    self.root = root
    cache = [:]
    listedCount = nil
    invalidated = []
    deleted = []
    snapshot = nil
    failed = false
    finishedPath = nil
    cloudPendingFiles = []
    exercises.install(ExerciseHistoryData(), loaded: false)
  }

  func refresh() async {
    guard !Task.isCancelled else { return }
    let session = sessionID
    var pending = beginRefresh()
    while let request = pending {
      let version = generation
      await request.value
      guard !Task.isCancelled, session == sessionID, version != generation else { return }
      pending = flight ?? (snapshotUpdate != nil ? beginRefresh() : nil)
    }
  }

  func workoutCount() async -> Int? {
    let session = sessionID
    await awaitSnapshot(session: session)
    guard session == sessionID else { return nil }
    if let listedCount { return listedCount }
    if listing == nil { _ = beginRefresh() }
    guard let listing else { return nil }
    return try? await listing.value.count
  }

  /// Starts listing and reading the vault without waiting for it.
  func prefetch() {
    _ = beginRefresh()
  }

  /// Waits until the latest disk cache write has finished.
  func awaitPersistence() async {
    await saving?.value
  }

  private func beginRefresh() -> Task<Void, Never>? {
    guard let root else { return nil }
    if let flight { return flight }
    let session = sessionID
    if snapshotUpdate != nil {
      return Task {
        await awaitSnapshot(session: session)
        guard session == sessionID else { return }
        await beginRefresh()?.value
      }
    }
    let source = source
    let cold = snapshot == nil
    // A cold launch is what the user is waiting on; later refreshes stay in the background.
    let priority: TaskPriority = cold ? .userInitiated : .utility
    let listing = Task.detached(priority: priority) {
      let scoped = root.startAccessingSecurityScopedResource()
      defer { if scoped { root.stopAccessingSecurityScopedResource() } }
      return try source.list(root)
    }
    self.listing = listing
    let scan = startScan(
      WorkoutScanRequest(
        root: root, source: source, previous: cache, snapshot: snapshot,
        invalidated: invalidated, deleted: deleted, ignoringDraft: finishedPath),
      listing: listing, restoring: cold && cache.isEmpty, priority: priority)
    self.scan = scan
    let generation = generation
    let flight = Task {
      let result = await scan.result
      guard generation == self.generation else { return }
      self.flight = nil
      self.scan = nil
      self.listing = nil
      publish(result, root: root)
    }
    self.flight = flight
    return flight
  }

  private func startScan(
    _ request: WorkoutScanRequest, listing: Task<[VaultWorkoutFile], Error>, restoring: Bool,
    priority: TaskPriority
  ) -> Task<WorkoutScanResult, Error> {
    let diskCache = restoring ? diskCache : nil
    let generation = generation
    let early: WorkoutScanProgress = { [weak self] snapshot, cache in
      await self?.publishEarly(snapshot, cache: cache, generation: generation)
    }
    return Task.detached(priority: priority) {
      var request = request
      if let restored = diskCache?.restore(
        root: request.root, source: request.source, ignoringDraft: request.ignoringDraft)
      {
        try Task.checkCancellation()
        await early(restored.snapshot, restored.cache)
        request.previous = restored.cache
        request.snapshot = restored.snapshot
      }
      let files = try await listing.value
      return try await WorkoutScanResult.scan(files: files, request: request, early: early)
    }
  }

  func changed(_ fileName: String, session: Int, finished: Bool = false) async {
    guard session == sessionID, root != nil else { return }
    cancelScan()
    invalidated.insert(fileName)
    deleted.remove(fileName)
    if finished { finishedPath = "workouts/\(fileName)" }
    await beginRefresh()?.value
  }

  func publishFinished(_ workout: HistoryWorkout, session: Int) async {
    guard session == sessionID, root != nil else { return }
    cancelScan()
    let name = workout.fileName
    cache[name] = CachedWorkoutFile(version: nil, workout: workout)
    invalidated.remove(name)
    deleted.remove(name)
    finishedPath = "workouts/\(name)"
    var workouts = pendingWorkouts ?? snapshot?.workouts ?? [:]
    workouts[name] = workout
    await rebuildSnapshot(from: workouts)
    guard session == sessionID else { return }
    prefetch()
  }

  func removed(_ fileName: String, session: Int) async {
    guard session == sessionID, root != nil else { return }
    cancelScan()
    deleted.insert(fileName)
    await beginRefresh()?.value
  }

  /// Drops a deleted file from memory without waiting on a full scan.
  func removeOptimistically(_ fileName: String, session: Int) async {
    guard session == sessionID, let root else { return }
    guard deleted.insert(fileName).inserted else { return }
    let wasScanning = flight != nil
    cancelScan()
    let hadCached = cache.removeValue(forKey: fileName) != nil
    if var workouts = pendingWorkouts ?? snapshot?.workouts,
      workouts.removeValue(forKey: fileName) != nil
    {
      await rebuildSnapshot(from: workouts)
    }
    if let listedCount, listedCount > 0 {
      self.listedCount = listedCount - 1
    }
    if hadCached {
      persist(cache, root: root)
    }
    if wasScanning { prefetch() }
    await awaitSnapshot(session: session)
  }

  private func rebuildSnapshot(from workouts: [String: HistoryWorkout]) async {
    snapshotUpdate?.cancel()
    pendingWorkouts = workouts
    let build = Task.detached(priority: .userInitiated) { () -> VaultWorkoutSnapshot? in
      guard !Task.isCancelled else { return nil }
      return VaultWorkoutSnapshot(Array(workouts.values))
    }
    let session = sessionID
    snapshotUpdate = Task {
      let updated = await withTaskCancellationHandler {
        await build.value
      } onCancel: {
        build.cancel()
      }
      guard !Task.isCancelled, let updated else { return }
      pendingWorkouts = nil
      snapshotUpdate = nil
      snapshot = updated
      exercises.install(updated.exercises, loaded: true)
    }
    // Callers read `snapshot` on the turn this returns. The build runs off this actor.
    await awaitSnapshot(session: session)
  }

  private func awaitSnapshot(session: Int) async {
    while session == sessionID, let snapshotUpdate {
      await snapshotUpdate.value
    }
  }

  private func cancelScan() {
    generation += 1
    listing?.cancel()
    listing = nil
    scan?.cancel()
    scan = nil
    flight = nil
  }

  private func publishEarly(
    _ snapshot: VaultWorkoutSnapshot, cache: [String: CachedWorkoutFile], generation: Int
  ) {
    guard generation == self.generation, self.snapshot == nil else { return }
    self.cache = cache
    self.snapshot = snapshot
    exercises.install(snapshot.exercises, loaded: true)
  }

  private func publish(_ result: Result<WorkoutScanResult, Error>, root: URL) {
    switch result {
    case .success(let result):
      cache = result.cache
      listedCount = result.listedCount
      invalidated = []
      deleted = []
      cloudPendingFiles = result.cloudPendingFiles
      failed = false
      if let updated = result.updated {
        snapshot = updated
        exercises.install(updated.exercises, loaded: true)
      }
      if result.cacheChanged { persist(result.cache, root: root) }
    case .failure:
      failed = true
    }
  }

  private func persist(_ cache: [String: CachedWorkoutFile], root: URL) {
    let diskCache = diskCache
    let previous = saving
    saving = Task.detached(priority: .utility) {
      await previous?.value
      diskCache.save(root, cache)
    }
  }
}
