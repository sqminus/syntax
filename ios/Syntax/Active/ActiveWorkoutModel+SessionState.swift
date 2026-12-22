import Foundation

extension ActiveWorkoutModel {
  var sessionNote: String? { document?.sessionNote }
  var canCloseEmptyWorkout: Bool {
    isStaged && queuedExercises.isEmpty && setTimer.timer.set == nil
  }

  @discardableResult
  func resetAfterWorkout() -> Task<Void, Never>? {
    setTimer.timer.onPhaseChange = nil
    setTimer.cancel()
    return endLiveWorkoutAndClearRestore()
  }

  func endLiveWorkoutAndClearRestore() -> Task<Void, Never>? {
    let ending = liveWorkout.end()
    // A repeat started from the summary may already own the single resume file.
    if let saved = try? restore.load(),
      saved.activityID == nil || saved.activityID == session?.activityID
    {
      try? restore.clear()
    }
    return ending
  }

  func prepareToClose() async {
    isClosing = true
    await queue.turn.acquire()
    if isStaged {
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
  func saveSession(
    changedSetCount: (exercise: UInt32, delta: Int)? = nil, documentDigest: String? = nil
  ) -> Bool {
    if !isEditingSavedWorkout { liveWorkout.requestRefresh() }
    guard hasWorkout, var snapshot = sessionSnapshot(changedSetCount: changedSetCount)
    else { return false }
    if let staged = stagedWorkout {
      // prepareFirstSet owns the recovery file once a commit has been prepared.
      guard pendingSetLog == nil, !isClosing else { return false }
      guard hasResumableWorkout else {
        // Removing the last exercise or clearing the last note must not revive
        // the previous draft on the next launch.
        if let saved = try? restore.load(), saved.stage != nil,
          saved.activityID == snapshot.activityID
        {
          try? restore.clear()
        }
        return true
      }
      snapshot.stage = StagedSession(
        root: staged.root, markdown: staged.markdown, upNextDigest: staged.upNext?.digest,
        scheduledDate: staged.scheduled?.date, scheduledRevision: staged.scheduled?.revision)
    }
    if let documentDigest { snapshot.documentDigest = documentDigest }
    do {
      try restore.save(snapshot)
      return true
    } catch {
      return false
    }
  }

  func sessionSnapshot(changedSetCount: (exercise: UInt32, delta: Int)? = nil)
    -> SessionSnapshot?
  {
    guard !isEditingSavedWorkout, let session else { return nil }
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
