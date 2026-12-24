import Foundation

@MainActor final class LiveWorkoutBridge {
  static let shared = LiveWorkoutBridge()

  private weak var workout: ActiveWorkoutModel?
  private let activities: RestLiveActivityManager
  private let restore: SessionRestore
  private let notifications: RestNotifications
  let durations: any RestDurationStoring
  private let turn = ReorderTurn()

  init(
    activities: RestLiveActivityManager = .shared,
    restore: SessionRestore = SessionRestore(root: ActiveWorkoutModel.resolveSessionRoot(nil)),
    notifications: RestNotifications? = nil,
    durations: any RestDurationStoring = RestSettingsStore()
  ) {
    self.activities = activities
    self.restore = restore
    self.notifications = notifications ?? RestNotifications()
    self.durations = durations
  }

  func register(_ workout: ActiveWorkoutModel) { self.workout = workout }

  func unregister(_ workout: ActiveWorkoutModel) {
    if self.workout === workout { self.workout = nil }
  }

  static func perform(_ action: LiveWorkoutAction, sessionID: UUID) async {
    await shared.perform(action, sessionID: sessionID)
  }

  func perform(_ action: LiveWorkoutAction, sessionID: UUID) async {
    await turn.acquire()
    if let workout, workout.session?.activityID == sessionID {
      await perform(action, in: workout)
    } else if workout?.session == nil {
      await restoreRest(action, sessionID: sessionID)
    }
    await turn.release()
  }

  private func perform(_ action: LiveWorkoutAction, in workout: ActiveWorkoutModel) async {
    guard !workout.isClosing else { return }
    switch action {
    case .adjustRest, .skipRest:
      await workout.liveWorkout.controlRest(action)
    case .toggleHoldPause:
      workout.setTimer.togglePause()
      await workout.liveWorkout.refresh()
    case .logHold:
      workout.setTimer.timer.tick(inForeground: false)
      guard workout.canLogSet, workout.readOnlyReasons == nil,
        workout.setTimer.timer.canLogFromActivity
      else { return }
      if case .pending = workout.acknowledgement { return }
      await workout.setTimer.finish(in: workout, log: true)
      await workout.liveWorkout.refresh()
    }
  }

  private func restoreRest(_ action: LiveWorkoutAction, sessionID: UUID) async {
    guard var snapshot = try? restore.load(), snapshot.activityID == sessionID,
      snapshot.pendingSetLog == nil, let deadline = snapshot.restDeadline,
      var state = activities.state(for: sessionID), state.restDeadline == deadline,
      let name = state.restExerciseName
    else { return }
    let now = Date()
    let total =
      snapshot.restTotalSeconds ?? RestSettingsStore().duration(for: name)
      ?? RestSettingsStore().defaultDuration
    let interval = RestInterval(endsAt: deadline, totalSeconds: total)
    guard let change = RestActivityChange(action, interval: interval, now: now) else { return }
    let restIndex = snapshot.restExerciseIndex
    snapshot.rest = change.interval.map {
      RestState(deadline: $0.endsAt, exerciseIndex: restIndex, totalSeconds: $0.totalSeconds)
    }
    guard (try? restore.save(snapshot)) != nil else { return }
    change.rememberDuration(for: name, in: durations)
    await notifications.skip()
    if let next = change.interval {
      state.phase = next.activityPhase(sessionStartedAt: state.sessionStartedAt, now: now)
      if next.endsAt > .now {
        await notifications.schedule(after: next.endsAt.timeIntervalSinceNow)
      }
    } else {
      state.phase = .lifting(sessionStartedAt: state.sessionStartedAt)
      state.restExerciseName = nil
    }
    await activities.updateExisting(sessionID: sessionID, state: state)
  }
}

enum RestActivityChange {
  case adjusted(RestInterval)
  case extended(RestInterval)
  case skipped

  init?(_ action: LiveWorkoutAction, interval: RestInterval, now: Date) {
    switch action {
    case .adjustRest(let seconds) where (seconds == -15 || seconds == 15) && now < interval.endsAt:
      self = .adjusted(interval.adjusted(by: seconds))
    case .adjustRest(30) where now >= interval.endsAt:
      self = .extended(RestInterval(endsAt: now + 30, totalSeconds: 30))
    case .skipRest where now < interval.endsAt:
      self = .skipped
    default:
      return nil
    }
  }

  var interval: RestInterval? {
    switch self {
    case .adjusted(let interval), .extended(let interval): interval
    case .skipped: nil
    }
  }

  func rememberDuration(for exercise: String, in durations: any RestDurationStoring) {
    if case .adjusted(let interval) = self {
      durations.setDuration(interval.totalSeconds, for: exercise)
    }
  }
}
