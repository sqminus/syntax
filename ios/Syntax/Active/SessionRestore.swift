import Foundation
import os

struct SessionLoggedSet: Codable, Equatable {
  var exerciseIndex: UInt32
  var text: String
}

/// App-private recovery only. There is no workout file to read until the first set commits.
struct StagedSession: Codable, Equatable {
  let root: URL
  let markdown: String
  let upNextDigest: String?
  let scheduledDate: String?
  let scheduledRevision: String?
}

/// A rest interval: the deadline anchors it, so no index or total exists without one.
struct RestState: Codable, Equatable {
  var deadline: Date
  var exerciseIndex: UInt32?
  var totalSeconds: Int?
}

struct ActivityState: Codable, Equatable {
  var id: UUID
  var startedAt: Date
}

struct SessionSnapshot: Equatable {
  static let schemaVersion = 2

  var workoutPath: String
  var currentExerciseIndex: UInt32
  var loggedSets: [SessionLoggedSet]
  var startedAt: Date?
  var rest: RestState?
  var exerciseTargets: [UInt32: String]?
  var exerciseOverlays: [UInt32: [Int: SetOverlay]]?
  var targetSetCounts: [UInt32: Int]?
  var exerciseHeadings: [String]?
  var loggedSetCounts: [Int]?
  var organization: WorkoutOrganization?
  var pendingSetLog: PendingSetLog?
  var documentDigest: String?
  var creationRoot: URL?
  var activity: ActivityState?
  var stage: StagedSession?
  var timedSet: SetTimerModel.Phase?
  var loggingModes: [UInt32: ExerciseLoggingMode]?
  var distanceUnits: [UInt32: DistanceUnit]?

  var restDeadline: Date? { rest?.deadline }
  var restExerciseIndex: UInt32? { rest?.exerciseIndex }
  var restTotalSeconds: Int? { rest?.totalSeconds }
  var activityID: UUID? { activity?.id }
  var activityStartedAt: Date? { activity?.startedAt }

  mutating func reconcileExercises(
    _ exercises: [ExerciseRecord], trustDuplicatePositions: Bool = true
  ) {
    let current = exercises.map(\.rawHeading)
    guard let exerciseHeadings = exerciseHeadings ?? (trustDuplicatePositions ? nil : current)
    else { return }
    let sameOrder = exerciseHeadings == current
    let oldGroups = Dictionary(grouping: exerciseHeadings.indices, by: { exerciseHeadings[$0] })
    let newGroups = Dictionary(grouping: current.indices, by: { current[$0] })
    var mapping: [UInt32: UInt32] = [:]
    var slotOffsets: [UInt32: Int] = [:]
    for oldIndex in exerciseHeadings.indices {
      let heading = exerciseHeadings[oldIndex]
      let newIndex: Int
      if sameOrder && trustDuplicatePositions {
        newIndex = oldIndex
      } else {
        guard oldGroups[heading]?.count == 1, let matches = newGroups[heading],
          matches.count == 1, let matched = matches.first
        else { continue }
        newIndex = matched
      }
      let index = UInt32(oldIndex)
      mapping[index] = exercises[newIndex].index
      if let oldCount = loggedSetCounts?.focusElement(at: oldIndex) {
        slotOffsets[index] = min(0, exercises[newIndex].sets.count - oldCount)
      }
    }
    exerciseOverlays = remapDrafts(using: mapping, slotOffsets: slotOffsets)
    exerciseTargets = remap(exerciseTargets, using: mapping)
    loggingModes = remap(loggingModes, using: mapping)
    distanceUnits = remap(distanceUnits, using: mapping)
    targetSetCounts = remap(targetSetCounts, using: mapping)
    loggedSets = loggedSets.compactMap {
      guard let index = mapping[$0.exerciseIndex] else { return nil }
      return SessionLoggedSet(exerciseIndex: index, text: $0.text)
    }
    currentExerciseIndex = mapping[currentExerciseIndex] ?? exercises.first?.index ?? 0
    organization?.reconcile(using: mapping)
    if let order = organization?.order, !order.isEmpty {
      let positioned = Set(order)
      organization?.order.append(
        contentsOf: exercises.map(\.index).filter { !positioned.contains($0) })
    }
    if var currentRest = rest {
      currentRest.exerciseIndex = currentRest.exerciseIndex.flatMap { mapping[$0] }
      rest = currentRest
    }
    if let attempt = pendingSetLog {
      pendingSetLog = mapping[attempt.exercise].map { index in
        PendingSetLog(
          commandID: attempt.commandID, exercise: index, warmup: attempt.warmup,
          recordedAt: attempt.recordedAt,
          candidateDigest: attempt.candidateDigest)
      }
    }
  }

  private func remapDrafts(using mapping: [UInt32: UInt32], slotOffsets: [UInt32: Int])
    -> [UInt32: [Int: SetOverlay]]
  {
    let drafts = exerciseOverlays ?? [:]
    return drafts.reduce(into: [:]) { result, entry in
      guard let index = mapping[entry.key] else { return }
      let offset = slotOffsets[entry.key] ?? 0
      for (slot, overlay) in entry.value {
        var overlay = overlay
        overlay.exerciseIndex = index
        result[index, default: [:]][slot + offset] = overlay
      }
    }
  }

  private func remap<Value>(_ values: [UInt32: Value]?, using mapping: [UInt32: UInt32])
    -> [UInt32: Value]?
  {
    values.map {
      $0.reduce(into: [:]) { result, entry in
        if let index = mapping[entry.key] { result[index] = entry.value }
      }
    }
  }
}

extension SessionSnapshot: Codable {
  private enum CodingKeys: String, CodingKey {
    case schemaVersion, workoutPath, currentExerciseIndex, loggedSets, startedAt, rest
    case exerciseTargets, exerciseOverlays, targetSetCounts, exerciseHeadings, loggedSetCounts
    case organization, pendingSetLog, documentDigest, creationRoot, activity, stage, timedSet
    case loggingModes, distanceUnits
    case overlays, restDeadline, restExerciseIndex, restTotalSeconds
    case activityID, activityStartedAt
  }

  init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    let version = try c.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? 1
    workoutPath = try c.decode(String.self, forKey: .workoutPath)
    currentExerciseIndex = try c.decode(UInt32.self, forKey: .currentExerciseIndex)
    loggedSets = try c.decodeIfPresent([SessionLoggedSet].self, forKey: .loggedSets) ?? []
    startedAt = try c.decodeIfPresent(Date.self, forKey: .startedAt)
    exerciseTargets = try c.decodeIfPresent([UInt32: String].self, forKey: .exerciseTargets)
    exerciseOverlays = try c.decodeIfPresent(
      [UInt32: [Int: SetOverlay]].self, forKey: .exerciseOverlays)
    targetSetCounts = try c.decodeIfPresent([UInt32: Int].self, forKey: .targetSetCounts)
    exerciseHeadings = try c.decodeIfPresent([String].self, forKey: .exerciseHeadings)
    loggedSetCounts = try c.decodeIfPresent([Int].self, forKey: .loggedSetCounts)
    organization = try c.decodeIfPresent(WorkoutOrganization.self, forKey: .organization)
    pendingSetLog = try c.decodeIfPresent(PendingSetLog.self, forKey: .pendingSetLog)
    documentDigest = try c.decodeIfPresent(String.self, forKey: .documentDigest)
    creationRoot = try c.decodeIfPresent(URL.self, forKey: .creationRoot)
    stage = try c.decodeIfPresent(StagedSession.self, forKey: .stage)
    timedSet = try c.decodeIfPresent(SetTimerModel.Phase.self, forKey: .timedSet)
    loggingModes = try c.decodeIfPresent(
      [UInt32: ExerciseLoggingMode].self, forKey: .loggingModes)
    distanceUnits = try c.decodeIfPresent([UInt32: DistanceUnit].self, forKey: .distanceUnits)
    if version >= 2 {
      rest = try c.decodeIfPresent(RestState.self, forKey: .rest)
      activity = try c.decodeIfPresent(ActivityState.self, forKey: .activity)
    } else {
      try migrateV1(c)
    }
  }

  private mutating func migrateV1(_ c: KeyedDecodingContainer<CodingKeys>) throws {
    if exerciseOverlays == nil,
      let overlays = try c.decodeIfPresent([Int: SetOverlay].self, forKey: .overlays),
      !overlays.isEmpty
    {
      exerciseOverlays = overlays.reduce(into: [:]) { result, entry in
        result[entry.value.exerciseIndex, default: [:]][entry.key] = entry.value
      }
    }
    rest = try c.decodeIfPresent(Date.self, forKey: .restDeadline).map {
      RestState(
        deadline: $0,
        exerciseIndex: try c.decodeIfPresent(UInt32.self, forKey: .restExerciseIndex),
        totalSeconds: try c.decodeIfPresent(Int.self, forKey: .restTotalSeconds))
    }
    activity = try c.decodeIfPresent(UUID.self, forKey: .activityID).map {
      // WHY: v1 restore fell back to the workout start, then to the restore time.
      ActivityState(
        id: $0,
        startedAt: try c.decodeIfPresent(Date.self, forKey: .activityStartedAt)
          ?? startedAt ?? Date())
    }
  }

  func encode(to encoder: Encoder) throws {
    var c = encoder.container(keyedBy: CodingKeys.self)
    try c.encode(Self.schemaVersion, forKey: .schemaVersion)
    try c.encode(workoutPath, forKey: .workoutPath)
    try c.encode(currentExerciseIndex, forKey: .currentExerciseIndex)
    try c.encode(loggedSets, forKey: .loggedSets)
    try c.encodeIfPresent(startedAt, forKey: .startedAt)
    try c.encodeIfPresent(rest, forKey: .rest)
    try c.encodeIfPresent(exerciseTargets, forKey: .exerciseTargets)
    try c.encodeIfPresent(exerciseOverlays, forKey: .exerciseOverlays)
    try c.encodeIfPresent(targetSetCounts, forKey: .targetSetCounts)
    try c.encodeIfPresent(exerciseHeadings, forKey: .exerciseHeadings)
    try c.encodeIfPresent(loggedSetCounts, forKey: .loggedSetCounts)
    try c.encodeIfPresent(organization, forKey: .organization)
    try c.encodeIfPresent(pendingSetLog, forKey: .pendingSetLog)
    try c.encodeIfPresent(documentDigest, forKey: .documentDigest)
    try c.encodeIfPresent(creationRoot, forKey: .creationRoot)
    try c.encodeIfPresent(activity, forKey: .activity)
    try c.encodeIfPresent(stage, forKey: .stage)
    try c.encodeIfPresent(timedSet, forKey: .timedSet)
    try c.encodeIfPresent(loggingModes, forKey: .loggingModes)
    try c.encodeIfPresent(distanceUnits, forKey: .distanceUnits)
  }
}

struct SetOverlay: Codable, Equatable {
  var exerciseIndex: UInt32
  var kind: String
  var weight: String
  var reps: String
  var unit: String
  var distanceUnit: String?
  var bodyweight: Bool
  var distance: String
  var duration: String
  var load: String
  var rpe: String
  var warmup: Bool
  var note: String
  var changedFields: Set<String>?

  init(_ draft: SetEntryDraft) {
    exerciseIndex = draft.exerciseIndex
    kind = draft.kind == .load ? "load" : "distance"
    weight = draft.weight
    reps = draft.reps
    unit = draft.unit == .kg ? "kg" : "lbs"
    distanceUnit = draft.distanceUnit.rawValue
    bodyweight = draft.bodyweight
    distance = draft.distance
    duration = draft.duration
    load = draft.load
    rpe = draft.rpe
    warmup = draft.warmup
    note = draft.note
    changedFields = draft.changedFields
  }

  var draft: SetEntryDraft {
    SetEntryDraft(
      exerciseIndex: exerciseIndex, kind: kind == "load" ? .load : .distance,
      weight: weight, reps: reps, unit: unit == "kg" ? .kg : .lbs,
      distanceUnit: distanceUnit.flatMap(DistanceUnit.init(rawValue:)) ?? .km,
      bodyweight: bodyweight, distance: distance, duration: duration, load: load,
      rpe: rpe, warmup: warmup, note: note, changedFields: changedFields)
  }
}

struct SessionRestore {
  static let quarantineLimit = 5

  let root: URL

  static func defaultRoot(fileManager: FileManager = .default) -> URL {
    #if DEBUG && targetEnvironment(simulator)
      if let run = SimulatorRun.simulatorRunRoot {
        return run.appending(path: "session", directoryHint: .isDirectory)
      }
    #endif
    let base = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
    let container = base ?? fileManager.temporaryDirectory
    return container.appending(path: "Syntax/SessionRestore", directoryHint: .isDirectory)
  }

  func save(_ session: SessionSnapshot) throws {
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    let data = try JSONEncoder().encode(session)
    try data.write(to: file, options: .atomic)
  }

  func load() throws -> SessionSnapshot? {
    guard FileManager.default.fileExists(atPath: file.path) else { return nil }
    return try JSONDecoder().decode(SessionSnapshot.self, from: Data(contentsOf: file))
  }

  func workoutDraftMarker() throws -> WorkoutDraftMarker? {
    guard let saved = try load(), saved.stage == nil else { return nil }
    let modified = try? file.resourceValues(forKeys: [.contentModificationDateKey])
      .contentModificationDate
    return WorkoutDraftMarker(path: saved.workoutPath, modified: modified)
  }

  func clear() throws {
    guard FileManager.default.fileExists(atPath: file.path) else { return }
    try FileManager.default.removeItem(at: file)
  }

  /// Moves an unreadable snapshot aside instead of deleting it, keeping the newest few.
  func quarantine(now: Date = Date()) throws {
    guard FileManager.default.fileExists(atPath: file.path) else { return }
    let folder = root.appending(path: "quarantine", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let stamp = String(format: "%015.0f", now.timeIntervalSince1970 * 1000)
    let name = "active-session-\(stamp)-\(UUID().uuidString.prefix(8)).json"
    try FileManager.default.moveItem(at: file, to: folder.appending(path: name))
    let kept = try FileManager.default.contentsOfDirectory(atPath: folder.path)
      .filter { $0.hasPrefix("active-session-") }.sorted()
    for old in kept.dropLast(Self.quarantineLimit) {
      try? FileManager.default.removeItem(at: folder.appending(path: old))
    }
  }

  /// The saved path, only when the open vault can read, parse and write it.
  ///
  /// A snapshot left by another vault is cleared and an unreadable one quarantined, so
  /// relaunching never opens a workout that cannot save. A slow provider keeps
  /// the snapshot for the next launch.
  func resumablePath(
    vault: VaultStore, onStale: @MainActor () async -> Void = {}
  ) async -> String? {
    let snapshot: SessionSnapshot?
    do {
      snapshot = try load()
    } catch is DecodingError {
      try? quarantine()
      await onStale()
      return nil
    } catch {
      // WHY: Protected app data can be temporarily unavailable during a cold launch.
      return nil
    }
    guard snapshot?.stage == nil, let path = snapshot?.workoutPath else { return nil }
    switch await Self.check(
      path, vault: vault, creationRoot: snapshot?.creationRoot,
      candidateDigest: snapshot?.pendingSetLog?.candidateDigest)
    {
    case .resumable: return path
    case .transient: return nil
    case .stale:
      if (try? load()) == snapshot {
        try? clear()
        await onStale()
      }
      return nil
    }
  }

  enum Check: Equatable {
    case resumable
    case transient
    case stale
  }

  static func check(
    _ path: String, vault: VaultStore, creationRoot: URL?, candidateDigest: String?
  ) async -> Check {
    guard await vault.recoveryVaultKey() != nil else { return .transient }
    guard await vault.isOpenWritable() else { return .stale }
    if let creationRoot, !(await vault.isOpen(root: creationRoot)) { return .stale }
    switch await vault.read(relativePath: path, root: creationRoot) {
    case .success((let data, let digest)):
      guard creationRoot == nil || digest == candidateDigest,
        let text = String(data: data, encoding: .utf8),
        let view = try? parseDocument(markdown: text), view.editability == .editable,
        !view.metadata.contains(where: {
          $0.key.caseInsensitiveCompare("status") == .orderedSame
            && $0.value.caseInsensitiveCompare("finished") == .orderedSame
        })
      else { return .stale }
      return .resumable
    case .failure(.timedOut), .failure(.cancelled):
      return .transient
    case .failure(.missingFolder) where creationRoot != nil:
      return .transient
    case .failure:
      return .stale
    }
  }

  private var file: URL {
    root.appending(path: "active-session.json")
  }
}

/// Serializes debounced background draft saves against synchronous structural writes
/// using a monotonic generation guard so a stale draft write can never overwrite newer state.
final class SessionRestoreWriter: @unchecked Sendable {
  private let restore: SessionRestore
  private let latestGeneration = OSAllocatedUnfairLock(initialState: UInt64(0))
  private let ioLock = NSLock()
  private let queue = DispatchQueue(label: "com.yuanjiasu.syntax.session-restore-writer")
  var onWrite: (@Sendable () -> Void)?

  init(restore: SessionRestore) {
    self.restore = restore
  }

  func nextGeneration() -> UInt64 {
    latestGeneration.withLock { gen in
      gen &+= 1
      return gen
    }
  }

  func writeAsync(_ snapshot: SessionSnapshot, generation: UInt64) async -> Bool {
    await withCheckedContinuation { continuation in
      queue.async { [self] in
        let saved = performWriteIfCurrent(snapshot, generation: generation)
        continuation.resume(returning: saved)
      }
    }
  }

  @discardableResult
  func saveImmediate(_ snapshot: SessionSnapshot, generation: UInt64) throws -> Bool {
    ioLock.lock()
    defer { ioLock.unlock() }
    guard latestGeneration.withLock({ $0 }) == generation else { return false }
    try restore.save(snapshot)
    onWrite?()
    return true
  }

  func clearImmediate(generation: UInt64) throws {
    ioLock.lock()
    defer { ioLock.unlock() }
    guard latestGeneration.withLock({ $0 }) == generation else { return }
    try restore.clear()
  }

  private func performWriteIfCurrent(_ snapshot: SessionSnapshot, generation: UInt64) -> Bool {
    ioLock.lock()
    defer { ioLock.unlock() }
    guard latestGeneration.withLock({ $0 }) == generation else { return false }
    do {
      try restore.save(snapshot)
      onWrite?()
      return true
    } catch {
      return false
    }
  }
}
