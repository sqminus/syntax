import Foundation

@MainActor
struct WorkoutStarter {
  func begin(repeating plan: RepeatLastPlan, model: ActiveWorkoutModel) async {
    await begin(title: plan.title, exercises: plan.exercises, model: model)
    let targets = plan.targetSetCounts(for: model.document?.exercises ?? [])
    model.setDefaults.targetSetCounts.merge(targets) { _, copied in copied }
    if model.stagedWorkout != nil { model.saveSession() }
  }

  func begin(title: String, exerciseNames: [String], model: ActiveWorkoutModel) async {
    await begin(
      title: title, exercises: exerciseNames.map { NextWorkoutExercise(name: $0) }, model: model)
  }

  func begin(
    title: String, exercises: [NextWorkoutExercise], note: String? = nil, model: ActiveWorkoutModel,
    expectedRoot: URL? = nil
  ) async {
    guard !model.hasWorkout else { return }
    guard let root = await model.coordinator.vault.openRoot(), !Task.isCancelled else {
      model.acknowledgement = model.failed(nil, SaveFailureReason.accessLost.message)
      return
    }
    guard expectedRoot == nil || expectedRoot == root, !model.hasWorkout else { return }
    model.stage(title: title, note: note, root: root)
    guard model.stagedWorkout != nil else { return }
    await model.appendExercises(planned: exercises)
    if let first = model.document?.exercises.first { model.selectExercise(first.index) }
  }
}
