import UIKit

@MainActor final class LiveWorkoutSession {
  private weak var workout: ActiveWorkoutModel?
  private var bridge: LiveWorkoutBridge?
  private let turn = ReorderTurn()
  private var restWake: Task<Void, Never>?
  private var wakeAt: Date?
  private var endTask: Task<Void, Never>?
  private var ended: Bool { endTask != nil }
  private var holdWake: Task<Void, Never>?
  private var refreshTask: Task<Void, Never>?
  private var lastActivityState: WorkoutActivityState?
  var refreshDebounce: Duration = .milliseconds(300)
  private(set) lazy var restTimer = RestTimerModel(
    notifications: workout?.setTimer.notifications ?? RestNotifications())

  init(workout: ActiveWorkoutModel) {
    self.workout = workout
  }

  func activate(bridge: LiveWorkoutBridge = .shared) {
    guard let workout, !ended else { return }
    self.bridge = bridge
    bridge.register(workout)
    workout.setTimer.timer.onPhaseChange = { [weak self] in
      guard let self, !self.ended else { return }
      self.workout?.saveSession()
      self.holdPhaseChanged()
    }
    if case .getReady = workout.setTimer.timer.phase { holdPhaseChanged() }
    requestRefresh()
  }

  func requestRefresh(debounced: Bool = false) {
    guard bridge != nil, !ended else { return }
    refreshTask?.cancel()
    if debounced {
      let delay = refreshDebounce
      refreshTask = Task { [weak self] in
        try? await Task.sleep(for: delay)
        guard !Task.isCancelled else { return }
        self?.refreshTask = nil
        await self?.refresh()
      }
    } else {
      refreshTask = Task { [weak self] in
        self?.refreshTask = nil
        await self?.refresh()
      }
    }
  }

  func refresh() async {
    await turn.acquire()
    await refreshInTurn()
    await turn.release()
  }

  @discardableResult
  func end() -> Task<Void, Never>? {
    if let endTask { return endTask }
    guard let workout, let sessionID = workout.session?.activityID else { return nil }
    bridge?.unregister(workout)
    restWake?.cancel()
    holdWake?.cancel()
    refreshTask?.cancel()
    refreshTask = nil
    lastActivityState = nil
    let turn = turn
    let activity = workout.restActivity
    let notifications = workout.restNotifications
    let task = Task {
      await turn.acquire()
      await notifications.cancel()
      await activity.end(sessionID: sessionID)
      await turn.release()
    }
    endTask = task
    WatchConnectivityPhoneSession.shared.publishCurrentSnapshot()
    return task
  }

  func controlRest(_ action: LiveWorkoutAction) async {
    await turn.acquire()
    await controlRestInTurn(action)
    await turn.release()
  }

  func clearRestFeedback() async {
    await turn.acquire()
    if !ended, let workout, workout.session != nil {
      scheduleRestEnd(at: nil)
      await restTimer.skip()
      await workout.restNotifications.cancel()
      await refreshInTurn()
    }
    await turn.release()
  }

  private func controlRestInTurn(_ action: LiveWorkoutAction) async {
    guard !ended, let bridge, let workout, workout.phase != .closing, let session = workout.session,
      workout.setTimer.timer.set == nil, let interval = workout.liveRestInterval,
      let change = RestActivityChange(action, interval: interval, now: .now)
    else { return }
    let index = session.restExerciseIndex
    let previousTotal = session.restTotalSeconds
    let exercise = workout.liveRestExerciseName
    session.restDeadline = change.interval?.endsAt
    session.restTotalSeconds = change.interval?.totalSeconds
    if change.interval == nil { session.restExerciseIndex = nil }
    guard workout.saveSession() else {
      session.restDeadline = interval.endsAt
      session.restTotalSeconds = previousTotal
      session.restExerciseIndex = index
      return
    }
    change.rememberDuration(for: exercise, in: bridge.durations)
    if change.interval == nil { await restTimer.skip() }
    await refreshInTurn()
  }

  private func refreshInTurn() async {
    guard bridge != nil, !ended, let workout, let session = workout.session else { return }
    await RestFeedbackBridge.adopt(
      model: workout, timer: restTimer, for: .appeared,
      inForeground: UIApplication.shared.applicationState == .active)
    guard !ended, workout.session === session else { return }
    if workout.stagedWorkout != nil && workout.setTimer.timer.set == nil {
      scheduleRestEnd(at: nil)
      let hadState = lastActivityState != nil
      lastActivityState = nil
      await workout.restActivity.end(sessionID: session.activityID)
      if hadState {
        WatchConnectivityPhoneSession.shared.publishCurrentSnapshot()
      }
    } else {
      scheduleRestEnd(at: workout.liveRestInterval?.endsAt)
      let nextState = workout.liveActivityState
      if nextState != lastActivityState {
        lastActivityState = nextState
        await workout.restActivity.show(sessionID: session.activityID, state: nextState)
        WatchConnectivityPhoneSession.shared.publishCurrentSnapshot()
      }
    }
  }

  private func holdPhaseChanged() {
    holdWake?.cancel()
    requestRefresh()
    guard !ended, let timer = workout?.setTimer.timer,
      case .getReady(let readyAt, _) = timer.phase
    else { return }
    let app = UIApplication.shared
    let assertion = app.beginBackgroundTask(withName: "Hold countdown") { [weak self] in
      self?.holdWake?.cancel()
    }
    holdWake = Task { [weak self, weak timer] in
      defer { if assertion != .invalid { app.endBackgroundTask(assertion) } }
      try? await Task.sleep(for: .seconds(max(0, readyAt.timeIntervalSinceNow)))
      guard !Task.isCancelled else { return }
      self?.holdWake = nil
      timer?.tick(inForeground: app.applicationState == .active)
      await self?.refresh()
    }
  }

  private func scheduleRestEnd(at deadline: Date?) {
    let upcoming = deadline.flatMap { $0 > .now ? $0 : nil }
    guard wakeAt != upcoming else { return }
    wakeAt = upcoming
    restWake?.cancel()
    guard let upcoming else { return }
    restWake = Task { [weak self] in
      let warningAt = upcoming - Double(RestRhythm.warningSeconds)
      let warningWait = warningAt.timeIntervalSinceNow
      if warningWait > 0 {
        try? await Task.sleep(for: .seconds(warningWait))
        guard !Task.isCancelled else { return }
        self?.restTimer.tick(inForeground: UIApplication.shared.applicationState == .active)
      }
      try? await Task.sleep(for: .seconds(max(0, upcoming.timeIntervalSinceNow)))
      guard !Task.isCancelled, let self else { return }
      restWake = nil
      wakeAt = nil
      await refresh()
    }
  }
}

extension ActiveWorkoutModel {
  var liveRestExerciseName: String {
    let index = session?.restExerciseIndex ?? draft.exerciseIndex
    return document?.exercises.first { $0.index == index }?.name ?? ""
  }

  var liveRestInterval: RestInterval? {
    guard let session, let deadline = session.restDeadline else { return nil }
    let total =
      session.restTotalSeconds
      ?? Int(restSeconds(session.restExerciseIndex ?? draft.exerciseIndex, document))
    return RestInterval(endsAt: deadline, totalSeconds: total)
  }

  var liveActivityState: WorkoutActivityState {
    let startedAt = session?.activityStartedAt ?? .now
    var state = WorkoutActivityState(
      exerciseName: "Workout", sessionStartedAt: startedAt,
      phase: .lifting(sessionStartedAt: startedAt))
    if let interval = liveRestInterval {
      state.phase = interval.activityPhase(sessionStartedAt: startedAt, now: .now)
      state.restExerciseName = liveRestExerciseName
    }
    if let hold = setTimer.timer.activityPhase { state.phase = hold }
    guard let exercise = liveActivityExercise else { return state }
    let slot = exercise.sets.count
    let target = targetSetCount(for: exercise)
    state.exerciseName = exercise.name
    if slot < target {
      state.setProgress = "Set \(slot + 1) of \(target)"
      state.nextSetPreview = liveSetDraft(for: exercise, at: slot).activityPreview
    }
    return state
  }

  private var liveActivityExercise: ExerciseRecord? {
    if let set = setTimer.timer.set {
      return document?.exercises.first { $0.index == set.exerciseIndex }
    }
    if let next = nextSupersetExercise,
      let exercise = queuedExercises.first(where: { $0.index == next })
    {
      return exercise
    }
    if let currentExercise, currentExercise.sets.count < targetSetCount(for: currentExercise) {
      return currentExercise
    }
    return queuedExercises.first { $0.sets.count < targetSetCount(for: $0) } ?? currentExercise
  }

  private func liveSetDraft(for exercise: ExerciseRecord, at slot: Int) -> SetEntryDraft {
    let occurrence = ExerciseHistoryLookup.occurrence(of: exercise, in: document?.exercises ?? [])
    let base = setDefaults.entryDraft(for: exercise, occurrence: occurrence, at: slot)
    return session?.drafts(for: exercise.index)[slot]?.applied(to: base) ?? base
  }
}

extension RestInterval {
  func activityPhase(sessionStartedAt: Date, now: Date) -> RestActivityAttributes.Phase {
    if now < endsAt {
      return .resting(startedAt: startedAt, endsAt: endsAt, totalSeconds: totalSeconds)
    }
    if now < endsAt + WorkoutActivityState.handoffDuration { return .restDone(endedAt: endsAt) }
    return .lifting(sessionStartedAt: sessionStartedAt)
  }
}

extension SetEntryDraft {
  fileprivate var activityPreview: String {
    switch kind {
    case .load:
      guard !reps.isEmpty else { return "" }
      if bodyweight { return "BW × \(reps)" }
      guard !weight.isEmpty else { return "" }
      return "\(weight) \(unit == .lbs ? "lbs" : "kg") × \(reps)"
    case .distance:
      if !distance.isEmpty { return Self.withDefaultDistanceUnit(distance, unit: distanceUnit) }
      guard let seconds = GymTimeFormatter.totalSeconds(from: duration), seconds > 0 else {
        return ""
      }
      return "\(GymTimeFormatter.formatSeconds(seconds)) hold"
    }
  }
}
