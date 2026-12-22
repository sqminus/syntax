import SwiftUI

extension EnvironmentValues {
  @Entry var startSetTimer: ((ExerciseFocusModel, Int) -> Void)? = nil
}

@MainActor @Observable final class SessionSetTimer {
  let timer: SetTimerModel
  let notifications: RestNotifications
  private var focus: ExerciseFocusModel?
  private(set) var isLogging = false

  init(timer: SetTimerModel? = nil) {
    let notifications = RestNotifications()
    self.notifications = notifications
    self.timer = timer ?? SetTimerModel(notifications: notifications)
  }

  func bind(_ focus: ExerciseFocusModel) {
    guard let set = timer.set, focus.exercise.index == set.exerciseIndex,
      focus.exercise.name == set.exerciseName
    else { return }
    self.focus = focus
  }

  func togglePause() {
    timer.tick(inForeground: false)
    switch timer.phase {
    case .running: timer.pause()
    case .paused: timer.resume()
    case .idle, .getReady: break
    }
  }

  func cancel() {
    timer.cancel()
    focus = nil
  }

  var blocksEntry: Bool { timer.set != nil || isLogging }

  func start(
    in focus: ExerciseFocusModel, at index: Int, workout: ActiveWorkoutModel,
    rest: RestTimerModel, keypad: GymKeypadState
  ) async {
    guard !blocksEntry, workout.canLogSet, !workout.isEditingSavedWorkout,
      workout.session != nil, workout.readOnlyReasons == nil,
      workout.draft.exerciseIndex == focus.exercise.index,
      focus.state(at: index) == .current, focus.isTimed(index)
    else { return }
    if case .pending = workout.acknowledgement { return }
    let draft = focus.draft(at: index)
    let seconds = GymTimeFormatter.totalSeconds(from: draft.duration)
    let set = SetTimerModel.TimedSet(
      exerciseIndex: focus.exercise.index, setIndex: index, exerciseName: focus.exercise.name,
      targetSeconds: seconds.flatMap { $0 > 0 ? $0 : nil })
    self.focus = focus
    keypad.dismiss()
    workout.session?.clearRest()
    workout.saveSession()
    timer.start(set)
    await rest.skip()
  }

  func finish(in workout: ActiveWorkoutModel, log: Bool) async {
    defer { focus = nil }
    guard let set = timer.set, let completion = timer.stopAndLog(), let focus,
      let exercise = workout.currentExercise,
      exercise.index == set.exerciseIndex, exercise.name == set.exerciseName,
      exercise.sets.count == set.setIndex, focus.state(at: set.setIndex) == .current
    else { return }
    focus.updateDraft(at: set.setIndex) { draft in
      draft.duration = GymTimeFormatter.formatSeconds(completion.seconds)
    }
    guard log, case .log = completion else { return }
    isLogging = true
    defer { isLogging = false }
    if await focus.logCurrent() {
      SetTimerModel.Cue.target.play()
    }
  }
}
