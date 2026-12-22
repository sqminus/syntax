import Foundation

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

struct SessionSnapshot: Codable, Equatable {
  var workoutPath: String
  var currentExerciseIndex: UInt32
  var overlays: [Int: SetOverlay] = [:]
  var loggedSets: [SessionLoggedSet]
  var startedAt: Date?
  var restDeadline: Date?
  var restExerciseIndex: UInt32?
  var exerciseTargets: [UInt32: String]?
  var exerciseOverlays: [UInt32: [Int: SetOverlay]]?
  var targetSetCounts: [UInt32: Int]?
  var exerciseHeadings: [String]?
  var loggedSetCounts: [Int]?
  var organization: WorkoutOrganization?
  var pendingSetLog: PendingSetLog?
  var documentDigest: String?
  var creationRoot: URL?
  var activityID: UUID?
  var activityStartedAt: Date?
  var restTotalSeconds: Int?
  var stage: StagedSession?
  var timedSet: SetTimerModel.Phase?
  var loggingModes: [UInt32: ExerciseLoggingMode]?
  var distanceUnits: [UInt32: DistanceUnit]?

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
    overlays = [:]
    organization?.reconcile(using: mapping)
    if let order = organization?.order, !order.isEmpty {
      let positioned = Set(order)
      organization?.order.append(
        contentsOf: exercises.map(\.index).filter { !positioned.contains($0) })
    }
    restExerciseIndex = restExerciseIndex.flatMap { mapping[$0] }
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
    let drafts = exerciseOverlays ?? [currentExerciseIndex: overlays]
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
  let root: URL

  static func defaultRoot(fileManager: FileManager = .default) -> URL {
    #if DEBUG && targetEnvironment(simulator)
      if let run = SnapshotLaunch.simulatorRunRoot {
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

  /// The saved path, only when the open vault can read, parse and write it.
  ///
  /// A snapshot left by another vault or an older build is cleared instead, so
  /// relaunching never opens a workout that cannot save. A slow provider keeps
  /// the snapshot for the next launch.
  func resumablePath(
    vault: VaultStore, onStale: @MainActor () async -> Void = {}
  ) async -> String? {
    let snapshot: SessionSnapshot?
    do {
      snapshot = try load()
    } catch is DecodingError {
      try? clear()
      await onStale()
      return nil
    } catch {
      // Protected app data can be temporarily unavailable during a cold launch.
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
    // No open vault yet is not a verdict on the snapshot.
    guard await vault.recoveryVaultKey() != nil else { return .transient }
    guard await vault.isOpenWritable() else { return .stale }
    if let creationRoot, !(await vault.isOpen(root: creationRoot)) { return .stale }
    switch await vault.read(relativePath: path, root: creationRoot) {
    case .data(let data, let digest):
      guard creationRoot == nil || digest == candidateDigest,
        let text = String(data: data, encoding: .utf8),
        let view = try? parseDocument(markdown: text), view.editability == .editable,
        !view.metadata.contains(where: {
          $0.key.caseInsensitiveCompare("status") == .orderedSame
            && $0.value.caseInsensitiveCompare("finished") == .orderedSame
        })
      else { return .stale }
      return .resumable
    case .timedOut, .cancelled:
      return .transient
    case .missingFolder where creationRoot != nil:
      return .transient
    case .staleBookmark, .missingFolder, .readOnlyProvider, .failed:
      return .stale
    }
  }

  private var file: URL {
    root.appending(path: "active-session.json")
  }
}
