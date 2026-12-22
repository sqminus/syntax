import Foundation

extension WatchSessionModel {
  func logSet() {
    guard let snapshot, let current else { return }
    send(makeCommand(sessionId: snapshot.sessionId, action: .addSet(addSet(for: current))))
  }

  func skipRest() {
    guard let snapshot else { return }
    restSkipped = true
    warningArmed = false
    send(makeCommand(sessionId: snapshot.sessionId, action: .skipRest))
  }

  func adjustRest(_ delta: Int) {
    guard let snapshot else { return }
    send(
      makeCommand(sessionId: snapshot.sessionId, action: .adjustRest(deltaSeconds: delta)))
  }

  func finishWorkout() {
    guard let snapshot else { return }
    finishingSessionId = snapshot.sessionId
    send(makeCommand(sessionId: snapshot.sessionId, action: .finishWorkout(health.finishSummary)))
    clearSession(stop: .save)
  }

  func addSet(for exercise: WatchExerciseSnapshot) -> WatchAddSet {
    var set = WatchAddSet(
      exerciseIndex: exercise.index, exerciseId: exercise.exerciseId, weight: draftWeight,
      weightUnit: draftUnit, reps: nil, completedAt: WatchProtocolCodec.epochSeconds(now()),
      kind: exercise.resolvedKind)
    switch exercise.resolvedKind {
    case .load:
      set.reps = max(draftReps, 1)
    case .bodyweight:
      set.weight = nil
      set.weightUnit = .bw
      set.reps = max(draftReps, 1)
    case .timed:
      set.weight = nil
      set.durationSeconds = draftDurationSeconds
      set.duration = WatchDurationText.format(seconds: draftDurationSeconds)
    case .distance:
      set.distanceValue = draftDistanceValue
      set.distanceUnit = draftDistanceUnit
      set.distance = WatchDistanceText.format(draftDistanceValue, unit: draftDistanceUnit)
      if draftIncludesDuration {
        set.durationSeconds = draftDurationSeconds
        set.duration = WatchDurationText.format(seconds: draftDurationSeconds)
      }
      if draftWeight == nil { set.weight = nil }
    }
    return set
  }

  func send(_ command: WatchWorkoutCommand) {
    link.send(command)
    refreshUnsyncedDot()
  }

  func makeCommand(sessionId: String, action: WatchWorkoutAction) -> WatchWorkoutCommand {
    WatchWorkoutCommand(
      schemaVersion: WatchProtocol.schemaVersion, commandId: UUID().uuidString,
      sessionId: sessionId, clientTimestamp: WatchProtocolCodec.epochSeconds(now()),
      sequence: link.nextSequence(sessionId: sessionId), source: .appleWatch, action: action)
  }
}
