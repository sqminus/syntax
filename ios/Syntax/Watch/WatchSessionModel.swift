import Combine
import Foundation

@MainActor
final class WatchSessionModel: ObservableObject {
  @Published var snapshot: WatchWorkoutSnapshot?
  @Published var focus: WatchCrownFocus = .weight {
    didSet {
      if focus == .duration { draftIncludesDuration = true }
      if oldValue != focus { syncCrownFromDraft() }
    }
  }
  @Published var crownValue: Double = 0
  @Published var heartRate: Int?
  @Published var activeCalories: Int?
  @Published var restRemainingSeconds = 0
  @Published var restTotalSeconds = 0
  @Published var selectedExerciseIndex: Int?
  @Published var showsUnsyncedDot = false
  @Published var prFlashing = false

  let link: WatchSessionLinking
  let health: WatchHealthTracking
  let haptics: WatchHapticPlaying
  let now: () -> Date
  var restTimer: Timer?
  var lastHapticSession: String?
  var lastHapticRestEnd: Int?
  var warningArmed = false
  var restSkipped = false
  var finishingSessionId: String?
  var endedSessionIds: Set<String> = []
  var draftWeight: Double?
  var draftReps: Int = 0
  var draftUnit: WatchWeightUnit = .kg
  var draftDurationSeconds = 60
  var draftDistanceValue = 1.0
  var draftDistanceUnit: WatchDistanceUnit = .km
  var draftIncludesDuration = true
  var followsPhoneExercise = true
  var prMoment = WatchPRMoment()

  init(
    link: WatchSessionLinking,
    health: WatchHealthTracking,
    haptics: WatchHapticPlaying,
    now: @escaping () -> Date = Date.init
  ) {
    self.link = link
    self.health = health
    self.haptics = haptics
    self.now = now
    configure()
  }

  private func configure() {
    link.onSnapshot = { [weak self] snapshot in
      self?.receiveSnapshot(snapshot)
    }
    link.onIdle = { [weak self] notice in
      self?.receiveIdle(notice)
    }
    link.onQueueChange = { [weak self] in
      self?.refreshUnsyncedDot()
    }
    health.onMetrics = { [weak self] heartRate, calories in
      self?.heartRate = heartRate
      self?.activeCalories = calories
    }
    health.onStarted = { [weak self] announcement in
      self?.link.announceHealth(announcement)
    }
  }

  var current: WatchExerciseSnapshot? {
    guard let snapshot else { return nil }
    let index = selectedExerciseIndex ?? snapshot.currentExerciseIndex
    return snapshot.orderedExercises.first { $0.index == index } ?? snapshot.currentExercise
  }

  var exerciseKind: WatchExerciseKind { current?.resolvedKind ?? .load }

  var setDots: [WatchSetDot] {
    guard let current else { return [] }
    return WatchDashboard.setDots(
      completedSets: current.completedSets, targetSets: current.targetSets)
  }

  var restClockText: String { WatchDashboard.restClock(restRemainingSeconds) }

  var restRingProgress: Double {
    WatchDashboard.restRingProgress(remaining: restRemainingSeconds, total: restTotalSeconds)
  }

  var restWarningActive: Bool {
    restRemainingSeconds > 0 && restRemainingSeconds <= WatchDashboard.warningSeconds
  }

  func start() {
    link.activate()
    startRestTicker()
    refreshUnsyncedDot()
  }

  func receiveSnapshot(_ snapshot: WatchWorkoutSnapshot?) {
    if snapshot == nil {
      receiveIdle(WatchIdleNotice(sessionId: self.snapshot?.sessionId, close: inferredClose()))
      return
    }
    apply(snapshot)
  }

  func receiveIdle(_ notice: WatchIdleNotice) {
    applyIdle(notice)
  }

  func tickRest() {
    guard snapshot != nil else { return }
    refreshRest()
  }

  func apply(_ incoming: WatchWorkoutSnapshot?) {
    guard let incoming else {
      applyIdle(WatchIdleNotice(sessionId: snapshot?.sessionId, close: inferredClose()))
      return
    }
    if endedSessionIds.contains(incoming.sessionId) { return }
    if let finishingSessionId {
      if incoming.sessionId == finishingSessionId { return }
      self.finishingSessionId = nil
    }
    let previous = snapshot
    snapshot = incoming
    if previous?.sessionId != incoming.sessionId {
      prMoment.reset()
      prFlashing = false
    }
    considerPR(incoming)
    adoptExerciseSelection(previous: previous, snapshot: incoming)
    if shouldReloadDraft(previous: previous, snapshot: incoming), let current {
      loadDraft(from: current)
    }
    health.startIfNeeded(sessionId: incoming.sessionId)
    refreshRest()
    refreshUnsyncedDot()
  }

  func clearSession(stop: WatchHealthStop = .discard) {
    snapshot = nil
    switch stop {
    case .save: health.finish()
    case .discard: health.discard()
    }
    heartRate = nil
    activeCalories = nil
    restRemainingSeconds = 0
    restTotalSeconds = 0
    selectedExerciseIndex = nil
    followsPhoneExercise = true
    warningArmed = false
    restSkipped = false
    prMoment.reset()
    prFlashing = false
    refreshUnsyncedDot()
  }

  private func applyIdle(_ notice: WatchIdleNotice) {
    if let sessionId = snapshot?.sessionId ?? finishingSessionId ?? notice.sessionId {
      endedSessionIds.insert(sessionId)
    }
    let stop: WatchHealthStop =
      finishingSessionId != nil ? .save : (notice.close == nil ? inferredStop() : notice.healthStop)
    finishingSessionId = nil
    clearSession(stop: stop)
  }

  private func inferredClose() -> WatchSessionClose? {
    finishingSessionId != nil ? .finished : nil
  }

  private func inferredStop() -> WatchHealthStop {
    finishingSessionId != nil ? .save : .discard
  }

  func considerPR(_ snapshot: WatchWorkoutSnapshot) {
    guard prMoment.consider(token: snapshot.prToken) else { return }
    haptics.play(.personalRecord)
    prFlashing = true
    let generation = prMoment.generation
    Task { @MainActor in
      try? await Task.sleep(for: .seconds(WatchDashboard.prFlashSeconds))
      self.endPRFlash(generation: generation)
    }
  }

  func endPRFlash(generation: Int) {
    prMoment.endFlash(generation: generation)
    prFlashing = prMoment.flashing
  }

  func restPreview(remainingSeconds: Int) -> String? {
    WatchDashboard.restPreview(remainingSeconds: remainingSeconds, snapshot: snapshot)
  }

  func refreshUnsyncedDot() {
    showsUnsyncedDot = link.hasUnsyncedCommands
  }
}
