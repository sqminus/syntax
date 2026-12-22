import Foundation
import Observation

@Observable
final class WorkoutSession {
  var workoutPath: String
  var currentExerciseIndex: UInt32
  private var exerciseOverlays: [UInt32: [Int: SetEntryDraft]]
  var loggedSets: [SessionLoggedSet]
  // A successfully logged first set establishes the clock.
  var startedAt: Date?
  var restDeadline: Date?
  var restExerciseIndex: UInt32?
  var restTotalSeconds: Int?
  private(set) var activityID = UUID()
  private(set) var activityStartedAt = Date()

  init(
    workoutPath: String,
    currentExerciseIndex: UInt32 = 0,
    exerciseOverlays: [UInt32: [Int: SetEntryDraft]] = [:],
    loggedSets: [SessionLoggedSet] = [],
    startedAt: Date? = nil,
    restDeadline: Date? = nil,
    restExerciseIndex: UInt32? = nil
  ) {
    self.workoutPath = workoutPath
    self.currentExerciseIndex = currentExerciseIndex
    self.exerciseOverlays = exerciseOverlays
    self.loggedSets = loggedSets
    self.startedAt = startedAt
    self.restDeadline = restDeadline
    self.restExerciseIndex = restExerciseIndex
  }

  convenience init(snapshot: SessionSnapshot) {
    self.init(
      workoutPath: snapshot.workoutPath,
      currentExerciseIndex: snapshot.currentExerciseIndex,
      exerciseOverlays: Self.restoredDrafts(snapshot),
      loggedSets: snapshot.loggedSets,
      startedAt: snapshot.startedAt,
      restDeadline: snapshot.restDeadline,
      restExerciseIndex: snapshot.restExerciseIndex
    )
    activityID = snapshot.activityID ?? activityID
    activityStartedAt = snapshot.activityStartedAt ?? snapshot.startedAt ?? activityStartedAt
    restTotalSeconds = snapshot.restTotalSeconds
  }

  var snapshot: SessionSnapshot {
    SessionSnapshot(
      workoutPath: workoutPath,
      currentExerciseIndex: currentExerciseIndex,
      overlays: drafts(for: currentExerciseIndex).mapValues(SetOverlay.init),
      loggedSets: loggedSets,
      startedAt: startedAt,
      restDeadline: restDeadline,
      restExerciseIndex: restExerciseIndex,
      exerciseOverlays: exerciseOverlays.isEmpty
        ? nil : exerciseOverlays.mapValues { $0.mapValues(SetOverlay.init) },
      activityID: activityID, activityStartedAt: activityStartedAt,
      restTotalSeconds: restTotalSeconds
    )
  }

  func drafts(for exerciseIndex: UInt32) -> [Int: SetEntryDraft] {
    exerciseOverlays[exerciseIndex] ?? [:]
  }

  func setDrafts(_ drafts: [Int: SetEntryDraft], for exerciseIndex: UInt32) {
    exerciseOverlays[exerciseIndex] = drafts.isEmpty ? nil : drafts
  }

  func discardLoggedDrafts(in exercises: [ExerciseRecord]) {
    for exerciseIndex in Array(exerciseOverlays.keys) {
      let exercise = exercises.first { $0.index == exerciseIndex }
      let pending =
        exercise.map { record in
          drafts(for: exerciseIndex).filter { $0.key >= record.sets.count }
        } ?? [:]
      setDrafts(pending, for: exerciseIndex)
    }
  }

  func removeExercise(at exerciseIndex: UInt32) {
    loggedSets = loggedSets.compactMap { set in
      guard set.exerciseIndex != exerciseIndex else { return nil }
      return SessionLoggedSet(
        exerciseIndex: set.exerciseIndex > exerciseIndex
          ? set.exerciseIndex - 1 : set.exerciseIndex,
        text: set.text)
    }
    exerciseOverlays[exerciseIndex] = nil
    for oldIndex in exerciseOverlays.keys.filter({ $0 > exerciseIndex }).sorted() {
      let shifted = drafts(for: oldIndex).mapValues { draft in
        var draft = draft
        draft.exerciseIndex = oldIndex - 1
        return draft
      }
      exerciseOverlays[oldIndex] = nil
      setDrafts(shifted, for: oldIndex - 1)
    }
  }

  func didLogCurrentSet(_ set: SessionLoggedSet, at slot: Int, date: Date = Date()) {
    startedAt = SessionClock.startInstant(existing: startedAt, loggedAt: date)
    loggedSets.append(set)
    var remaining = drafts(for: set.exerciseIndex)
    remaining[slot] = nil
    setDrafts(remaining, for: set.exerciseIndex)
  }

  func didDeleteSet(exerciseIndex: UInt32, at slot: Int) {
    let positions = loggedSets.indices.filter { loggedSets[$0].exerciseIndex == exerciseIndex }
    if let position = positions.focusElement(at: slot) { loggedSets.remove(at: position) }
    if loggedSets.isEmpty { startedAt = nil }
    setDrafts(
      WorkoutMath.overlaysAfterDeleting(drafts(for: exerciseIndex), slot: slot), for: exerciseIndex)
  }

  private static func restoredDrafts(_ snapshot: SessionSnapshot) -> [UInt32: [Int: SetEntryDraft]]
  {
    if let stored = snapshot.exerciseOverlays {
      return stored.mapValues { $0.mapValues(\.draft) }
    }
    var drafts: [UInt32: [Int: SetEntryDraft]] = [:]
    for (slot, overlay) in snapshot.overlays {
      drafts[overlay.exerciseIndex, default: [:]][slot] = overlay.draft
    }
    return drafts
  }

  func startRest(at date: Date, duration: TimeInterval, exerciseIndex: UInt32? = nil) {
    restDeadline = WorkoutClock.restDeadline(startedAt: date, duration: duration)
    restExerciseIndex = exerciseIndex
    restTotalSeconds = Int(duration)
  }

  func clearRest() {
    restDeadline = nil
    restExerciseIndex = nil
    restTotalSeconds = nil
  }

  func remainingRestSeconds(at date: Date) -> Int {
    guard let restDeadline else { return 0 }
    return WorkoutClock.remainingRestSeconds(deadline: restDeadline, now: date)
  }
}

extension ActiveWorkoutModel {
  func prepareSetLog(_ command: EditCommand) -> (@Sendable (String) async -> Void)? {
    guard session != nil, case .addSet(let exercise, let spec) = command.mutation else {
      return nil
    }
    return { [weak self] digest in
      let attempt = PendingSetLog(
        commandID: command.id, exercise: exercise, warmup: spec.warmup,
        recordedAt: Date(), candidateDigest: digest)
      await self?.recordPreparedSetLog(attempt)
    }
  }

  private func recordPreparedSetLog(_ attempt: PendingSetLog) {
    pendingSetLog = attempt
    saveSession()
  }

  func observeRecoveredSetLog(commandID: UUID? = nil, alreadyOnDisk: Bool = true) {
    guard let session, let attempt = pendingSetLog, readDigest == attempt.candidateDigest,
      commandID.map({ $0 == attempt.commandID }) ?? true,
      let exercise = document?.exercises.first(where: { $0.index == attempt.exercise }),
      let set = exercise.sets.last
    else { return }
    let loggedAt = alreadyOnDisk ? attempt.recordedAt : Date()
    if let spec = SetEntryDraft.from(set: set, exerciseIndex: exercise.index).spec() {
      setDefaults.record(.addSet(exerciseIndex: exercise.index, draft: spec), in: [exercise])
    }
    session.didLogCurrentSet(
      SessionLoggedSet(exerciseIndex: exercise.index, text: ""), at: exercise.sets.count - 1,
      date: loggedAt)
    pendingSetLog = nil
    // The recovered document already includes the saved row.
    registerRest(after: exercise.index, warmup: attempt.warmup, at: loggedAt, additionalSets: 0)
    saveSession()
  }
}
