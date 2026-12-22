import Foundation

@MainActor
enum WatchSnapshotBuilder {
  static func snapshot(
    from workout: ActiveWorkoutModel, now: Date = Date(),
    bests: ((String) -> ExerciseBests?)? = nil,
    unit: WeightUnit = WeightUnit.preferred()
  ) -> WatchWorkoutSnapshot? {
    guard let session = workout.session, let document = workout.document,
      !document.exercises.isEmpty
    else { return nil }
    let exercises = workout.queuedExercises.map { row(for: $0, in: workout) }
    let currentIndex = Int(session.currentExerciseIndex)
    guard let current = exercises.first(where: { $0.index == currentIndex }) ?? exercises.first
    else { return nil }
    let remaining = session.remainingRestSeconds(at: now)
    var snapshot = WatchWorkoutSnapshot(
      schemaVersion: WatchProtocol.schemaVersion,
      sessionId: session.activityID.uuidString,
      updatedAt: WatchProtocolCodec.epochSeconds(now),
      currentExerciseIndex: current.index,
      currentExercise: current,
      orderedExercises: exercises,
      restEndsAt: remaining > 0 ? session.restDeadline.map(WatchProtocolCodec.epochSeconds) : nil,
      restRemainingSeconds: remaining)
    snapshot.nextSetPreview = WatchDashboard.nextSetLine(from: snapshot)
    let lookup =
      bests ?? { name in VaultWorkoutIndex.appIndex?.exercises.bests(for: name) }
    snapshot.prToken = prToken(
      sessionId: snapshot.sessionId, currentIndex: current.index, document: document, bests: lookup,
      unit: unit)
    return snapshot
  }

  private static func prToken(
    sessionId: String, currentIndex: Int, document: DocumentView,
    bests: (String) -> ExerciseBests?, unit: WeightUnit
  ) -> String? {
    guard
      let exercise = document.exercises.first(where: { Int($0.index) == currentIndex })
        ?? document.exercises.first,
      PersonalRecordCheck.moment(
        afterLogging: exercise.sets, against: bests(exercise.name), unit: unit) != nil
    else { return nil }
    return "\(sessionId):\(exercise.index):\(exercise.sets.count)"
  }

  private static func row(
    for exercise: ExerciseRecord, in workout: ActiveWorkoutModel
  ) -> WatchExerciseSnapshot {
    let values = targetValues(for: exercise, in: workout)
    return WatchExerciseSnapshot(
      exerciseId: String(exercise.index),
      index: Int(exercise.index),
      name: exercise.name,
      weight: values.weight,
      weightUnit: values.weightUnit,
      reps: values.reps,
      completedSets: exercise.sets.count,
      targetSets: workout.targetSetCount(for: exercise),
      restSeconds: Int(restSeconds(exercise.index, workout.document)),
      kind: values.kind,
      duration: values.duration,
      durationSeconds: values.durationSeconds,
      distance: values.distance,
      distanceValue: values.distanceValue,
      distanceUnit: values.distanceUnit)
  }

  private static func targetValues(
    for exercise: ExerciseRecord, in workout: ActiveWorkoutModel
  ) -> WatchExerciseSnapshotValues {
    if let last = exercise.sets.last(where: { !$0.warmup }) ?? exercise.sets.last {
      return WatchSetMapping.snapshotFields(
        exercise: exercise, draft: SetEntryDraft(), last: last)
    }
    if workout.draft.exerciseIndex == exercise.index, workout.draft.spec() != nil {
      return WatchSetMapping.snapshotFields(
        exercise: exercise, draft: workout.draft, last: nil)
    }
    let exercises = workout.document?.exercises ?? []
    let occurrence = ExerciseHistoryLookup.occurrence(of: exercise, in: exercises)
    let draft = workout.setDefaults.entryDraft(
      for: exercise, occurrence: max(occurrence, 1), at: exercise.sets.count)
    return WatchSetMapping.snapshotFields(exercise: exercise, draft: draft, last: nil)
  }
}
