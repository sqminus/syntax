import Foundation

extension ActiveWorkoutModel {
  var sessionNote: String? { document?.sessionNote }
  var canCloseEmptyWorkout: Bool {
    stagedWorkout != nil && queuedExercises.isEmpty && setTimer.timer.set == nil
  }

  @discardableResult
  func resetAfterWorkout() -> Task<Void, Never>? {
    setTimer.timer.onPhaseChange = nil
    setTimer.cancel()
    return endLiveWorkoutAndClearRestore()
  }

  func endLiveWorkoutAndClearRestore() -> Task<Void, Never>? {
    let generation = cancelPendingDraftSave()
    let ending = liveWorkout.end()
    if let saved = try? restore.load(),
      saved.activityID == nil || saved.activityID == session?.activityID
    {
      try? restoreWriter.clearImmediate(generation: generation)
    }
    return ending
  }

  func prepareToClose() async {
    phase = .closing
    await queue.turn.acquire()
    if stagedWorkout != nil {
      await discardPreparedFirstSet()
    } else if pendingSetLog != nil {
      await discardPendingEdit()
    }
    await queue.turn.release()
  }

  func installSession(from previous: SessionSnapshot, trustDuplicatePositions: Bool? = nil) {
    var snapshot = previous
    if let document {
      let digestMatches =
        readDigest.map {
          $0 == snapshot.documentDigest || $0 == snapshot.pendingSetLog?.candidateDigest
        } ?? false
      snapshot.reconcileExercises(
        document.exercises, trustDuplicatePositions: trustDuplicatePositions ?? digestMatches)
    }
    let restored = WorkoutSession(snapshot: snapshot)
    if let document { restored.discardLoggedDrafts(in: document.exercises) }
    pendingSetLog = snapshot.pendingSetLog
    organization = snapshot.organization ?? WorkoutOrganization()
    queue.order = organization.order
    restoreClock(restored)
    session = restored
    setDefaults.exerciseTargets = [:]
    setDefaults.targetSetCounts = [:]
    for (index, text) in snapshot.exerciseTargets ?? [:] {
      setDefaults.setTarget(text, for: index)
    }
    if let counts = snapshot.targetSetCounts { setDefaults.targetSetCounts = counts }
    setDefaults.loggingModes = snapshot.loggingModes ?? [:]
    setDefaults.distanceUnits = snapshot.distanceUnits ?? [:]
    if let phase = snapshot.timedSet,
      let current = document?.exercises.first(where: {
        $0.index == snapshot.currentExerciseIndex
      })
    {
      setTimer.timer.restore(phase, for: current)
    }
    observeRecoveredSetLog()
    selectExercise(snapshot.currentExerciseIndex)
  }

  func restoreClock(_ session: WorkoutSession) {
    guard let document, !document.exercises.contains(where: { !$0.sets.isEmpty }) else { return }
    session.loggedSets = []
    session.startedAt = nil
    session.clearRest()
  }

  func resetSessionClock() {
    session?.loggedSets = []
    session?.startedAt = nil
    session?.clearRest()
    liveWorkout.requestRefresh()
  }

  @discardableResult
  func cancelPendingDraftSave() -> UInt64 {
    draftSaveTask?.cancel()
    draftSaveTask = nil
    hasPendingDraftSave = false
    return restoreWriter.nextGeneration()
  }

  func scheduleDraftSave() {
    liveWorkout.requestRefresh(debounced: true)
    guard hasWorkout else { return }
    draftSaveTask?.cancel()
    let generation = restoreWriter.nextGeneration()
    hasPendingDraftSave = true
    let debounce = draftSaveDebounce
    draftSaveTask = Task { [weak self] in
      try? await Task.sleep(for: debounce)
      guard !Task.isCancelled, let self else { return }
      guard let snapshot = prepareSnapshotForSave() else {
        hasPendingDraftSave = false
        return
      }
      let saved = await restoreWriter.writeAsync(snapshot, generation: generation)
      if saved {
        hasPendingDraftSave = false
      }
    }
  }

  @discardableResult
  func flushPendingDraftSave() -> Bool {
    guard hasPendingDraftSave else { return false }
    return saveSession()
  }

  @discardableResult
  func saveSnapshotImmediate(_ snapshot: SessionSnapshot) throws -> Bool {
    let generation = cancelPendingDraftSave()
    return try restoreWriter.saveImmediate(snapshot, generation: generation)
  }

  func clearRestoreImmediate() {
    let generation = cancelPendingDraftSave()
    try? restoreWriter.clearImmediate(generation: generation)
  }

  private func prepareSnapshotForSave(
    changedSetCount: (exercise: UInt32, delta: Int)? = nil, documentDigest: String? = nil
  ) -> SessionSnapshot? {
    guard hasWorkout, var snapshot = sessionSnapshot(changedSetCount: changedSetCount)
    else { return nil }
    if let staged = stagedWorkout {
      guard pendingSetLog == nil, phase != .closing else { return nil }
      guard hasResumableWorkout else {
        if let saved = try? restore.load(), saved.stage != nil,
          saved.activityID == snapshot.activityID
        {
          clearRestoreImmediate()
        }
        return nil
      }
      snapshot.stage = StagedSession(
        root: staged.root, markdown: staged.markdown, upNextDigest: staged.upNext?.digest,
        scheduledDate: staged.scheduled?.date, scheduledRevision: staged.scheduled?.revision)
    }
    if let documentDigest { snapshot.documentDigest = documentDigest }
    return snapshot
  }

  @discardableResult
  func saveSession(
    changedSetCount: (exercise: UInt32, delta: Int)? = nil, documentDigest: String? = nil
  ) -> Bool {
    let generation = cancelPendingDraftSave()
    liveWorkout.requestRefresh()
    guard hasWorkout, var snapshot = sessionSnapshot(changedSetCount: changedSetCount)
    else { return false }
    if let staged = stagedWorkout {
      guard pendingSetLog == nil, phase != .closing else { return false }
      guard hasResumableWorkout else {
        if let saved = try? restore.load(), saved.stage != nil,
          saved.activityID == snapshot.activityID
        {
          try? restoreWriter.clearImmediate(generation: generation)
        }
        return true
      }
      snapshot.stage = StagedSession(
        root: staged.root, markdown: staged.markdown, upNextDigest: staged.upNext?.digest,
        scheduledDate: staged.scheduled?.date, scheduledRevision: staged.scheduled?.revision)
    }
    if let documentDigest { snapshot.documentDigest = documentDigest }
    do {
      return try restoreWriter.saveImmediate(snapshot, generation: generation)
    } catch {
      return false
    }
  }

  func sessionSnapshot(changedSetCount: (exercise: UInt32, delta: Int)? = nil)
    -> SessionSnapshot?
  {
    guard let session else { return nil }
    var snapshot = session.snapshot
    var arrangement = organization
    arrangement.order = queue.order
    snapshot.organization = arrangement
    snapshot.pendingSetLog = pendingSetLog
    snapshot.documentDigest = readDigest
    if setTimer.timer.set != nil { snapshot.timedSet = setTimer.timer.phase }
    if !setDefaults.loggingModes.isEmpty { snapshot.loggingModes = setDefaults.loggingModes }
    if !setDefaults.distanceUnits.isEmpty { snapshot.distanceUnits = setDefaults.distanceUnits }
    snapshot.exerciseHeadings = document?.exercises.map(\.rawHeading)
    snapshot.loggedSetCounts = document?.exercises.map { exercise in
      let delta = changedSetCount?.exercise == exercise.index ? changedSetCount?.delta ?? 0 : 0
      return exercise.sets.count + delta
    }
    let targets = setDefaults.exerciseTargets
    if !targets.isEmpty { snapshot.exerciseTargets = targets.mapValues(\.text) }
    if !setDefaults.targetSetCounts.isEmpty {
      snapshot.targetSetCounts = setDefaults.targetSetCounts
    }
    return snapshot
  }
}
