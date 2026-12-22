import Foundation

extension ActiveWorkoutModel {
  var canLogSet: Bool {
    !isClosing && !isFinishing && !isSavingFirstSet && !(isStaged && pendingSetLog != nil)
  }

  var canFinishWorkout: Bool {
    FinishCleanup.canFinish(document?.exercises ?? [])
  }

  var hasLoggedSets: Bool {
    canFinishWorkout || session?.loggedSets.isEmpty == false
  }

  /// Planned rows with nothing logged yet; finishing drops them.
  var unloggedSetCount: Int {
    queuedExercises.reduce(0) { $0 + max(0, targetSetCount(for: $1) - $1.sets.count) }
  }

  func finish(using finisher: WorkoutFinishModel? = nil) async {
    guard !isFinishing, !isClosing, !isEditingSavedWorkout, session != nil else { return }
    isFinishing = true
    defer { isFinishing = false }
    await queue.turn.acquire()
    await finishWorkout(using: finisher)
    await queue.turn.release()
  }

  private func finishWorkout(using finisher: WorkoutFinishModel?) async {
    guard !isClosing, let path = relativePath, readDigest != nil, canFinishWorkout else {
      acknowledgement = failed(nil, EditCopy.notSaved)
      return
    }
    guard readOnlyReasons == nil else {
      acknowledgement = failed(nil, ActiveCopy.readOnly)
      return
    }
    switch acknowledgement {
    case .pending, .conflict, .needsReview: return
    default: break
    }
    if let pendingSetLog {
      acknowledgement = .pending(
        EditNotice(commandID: pendingSetLog.commandID, message: EditCopy.stillPending, digest: nil))
      return
    }

    let now = Date()
    let elapsedSeconds = session?.startedAt.map {
      UInt32(clamping: WorkoutClock.elapsedSeconds(startedAt: $0, now: now))
    }
    computedDuration = WorkoutClock.duration(elapsedSeconds: elapsedSeconds)
    setTimer.cancel()
    guard await applySuggestedTitleIfDefault(at: now), !isClosing else { return }
    guard let finishDigest = readDigest else {
      acknowledgement = failed(nil, EditCopy.notSaved)
      return
    }
    if let finisher {
      await finisher.finish(
        path: path, expectedDigest: finishDigest, exercises: document?.exercises ?? [],
        elapsedSeconds: elapsedSeconds)
      acknowledgement = finisher.status
      if finisher.status.isSaved {
        finishIntegrations(exercises: finisher.summary ?? [], endedAt: now)
        let ending = endLiveWorkoutAndClearRestore()
        session = nil
        WatchConnectivityPhoneSession.shared.publishCurrentSnapshot()
        await ending?.value
      }
    } else {
      await commitInTurn(
        path: path, digest: finishDigest, mutation: .finishWorkout, saving: ActiveCopy.savingWorkout
      )
    }
    if acknowledgement.isSaved { isClosing = true }
  }

  private func applySuggestedTitleIfDefault(at date: Date) async -> Bool {
    guard document?.heading?.title == RoutineGenerator.freestyleTitle,
      let exercises = document?.exercises
    else { return true }
    let suggested = WorkoutTitleSuggester.suggest(exercises: exercises, at: date)
    guard suggested != RoutineGenerator.freestyleTitle else { return true }
    return await renameWorkoutInTurn(to: suggested)
  }

  /// Runs after the vault save is confirmed, so neither integration can block
  /// or undo that save.
  private func finishIntegrations(exercises: [ExerciseRecord], endedAt: Date) {
    let sessionId = session?.activityID.uuidString
    let watchWorkoutId = sessionId.flatMap { WatchHealthOwnership.shared.workoutId(for: $0) }
    healthWriter.saveCompleted(
      exercises: exercises, startedAt: session?.startedAt, endedAt: endedAt,
      watchWorkoutId: watchWorkoutId)
    if let sessionId { WatchHealthOwnership.shared.clear(sessionId: sessionId) }
  }
}
