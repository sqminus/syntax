import Foundation
import Observation
import UIKit

@MainActor @Observable final class SetTimerModel {
  static let preparationSeconds = 3

  struct TimedSet: Codable, Equatable {
    let exerciseIndex: UInt32
    let setIndex: Int
    let exerciseName: String
    let targetSeconds: Int?
  }

  struct Run: Codable, Equatable {
    let startedAt: Date
    var accumulatedPause: TimeInterval = 0
    var targetNotified = false
    let set: TimedSet

    func elapsed(at date: Date) -> TimeInterval {
      max(0, date.timeIntervalSince(startedAt) - accumulatedPause)
    }

    var targetAt: Date? {
      guard let target = set.targetSeconds, !targetNotified else { return nil }
      return startedAt.addingTimeInterval(accumulatedPause + Double(target))
    }
  }

  enum Phase: Codable, Equatable {
    case idle
    case getReady(endsAt: Date, set: TimedSet)
    case running(Run)
    case paused(elapsed: TimeInterval, pausedAt: Date, run: Run)
  }

  enum Completion: Equatable {
    case fill(seconds: Int)
    case log(seconds: Int)

    var seconds: Int {
      switch self {
      case .fill(let seconds), .log(let seconds): seconds
      }
    }
  }

  enum Cue: Equatable {
    case countdown
    case go
    case target

    @MainActor func play() {
      switch self {
      case .countdown: UIImpactFeedbackGenerator(style: .light).impactOccurred()
      case .go: UIImpactFeedbackGenerator(style: .medium).impactOccurred()
      case .target: UINotificationFeedbackGenerator().notificationOccurred(.success)
      }
    }
  }

  private(set) var phase: Phase = .idle {
    didSet { if phase != oldValue { onPhaseChange?() } }
  }
  @ObservationIgnored var onPhaseChange: (() -> Void)?

  var activityPhase: RestActivityAttributes.Phase? {
    let status: RestActivityAttributes.HoldStatus
    switch phase {
    case .idle:
      return nil
    case .getReady(let endsAt, _):
      status = .getReady(endsAt: endsAt)
    case .running(let run):
      let start = run.startedAt + run.accumulatedPause
      status = .running(
        effectiveStart: start, targetAt: run.set.targetSeconds.map { start + Double($0) })
    case .paused(let elapsed, _, _):
      status = .paused(elapsedSeconds: Int(elapsed))
    }
    return .holding(status: status, targetSeconds: set?.targetSeconds)
  }

  var canLogFromActivity: Bool {
    switch phase {
    case .running, .paused: true
    case .idle, .getReady: false
    }
  }
  private var lastCountdown = 0
  private let now: () -> Date
  private let keepAwake: @MainActor (Bool) -> Void
  private let feedback: @MainActor (Cue) -> Void
  private let notifications: RestNotifications?

  init(
    notifications: RestNotifications? = nil,
    now: @escaping () -> Date = Date.init,
    keepAwake: @escaping @MainActor (Bool) -> Void = {
      UIApplication.shared.isIdleTimerDisabled = $0
    },
    feedback: @escaping @MainActor (Cue) -> Void = { $0.play() }
  ) {
    self.notifications = notifications
    self.now = now
    self.keepAwake = keepAwake
    self.feedback = feedback
  }

  var set: TimedSet? {
    switch phase {
    case .idle: nil
    case .getReady(_, let set): set
    case .running(let run), .paused(_, _, let run): run.set
    }
  }

  /// Resume against the original clock. Never infer a logged set from elapsed time.
  func restore(_ saved: Phase, for exercise: ExerciseRecord) {
    guard phase == .idle else { return }
    let timed: TimedSet
    switch saved {
    case .idle: return
    case .getReady(_, let set): timed = set
    case .running(let run), .paused(_, _, let run): timed = run.set
    }
    guard timed.exerciseIndex == exercise.index, timed.exerciseName == exercise.name,
      timed.setIndex == exercise.sets.count
    else { return }
    phase = saved
    tick(inForeground: false)
    if case .paused = phase { return }
    keepAwake(true)
    scheduleTargetAlert()
  }

  func start(_ set: TimedSet) {
    guard phase == .idle else { return }
    phase = .getReady(endsAt: now() + Double(Self.preparationSeconds), set: set)
    lastCountdown = Self.preparationSeconds
    keepAwake(true)
    feedback(.countdown)
    scheduleTargetAlert()
  }

  func countdown(endingAt deadline: Date, at date: Date) -> Int {
    max(0, Int(ceil(deadline.timeIntervalSince(date))))
  }

  func tick(inForeground: Bool) {
    let date = now()
    if case .getReady(let endsAt, let set) = phase {
      let remaining = countdown(endingAt: endsAt, at: date)
      if remaining == 0 {
        beginRun(set, at: endsAt, playsGo: inForeground && date.timeIntervalSince(endsAt) < 1)
      } else if remaining != lastCountdown {
        lastCountdown = remaining
        if inForeground { feedback(.countdown) }
      }
    }
    if case .running(var run) = phase, let targetAt = run.targetAt, date >= targetAt {
      run.targetNotified = true
      phase = .running(run)
      if inForeground {
        notifications?.cancelSetTarget()
        feedback(.target)
      }
    }
  }

  func skipCountdown() {
    guard case .getReady(let endsAt, let set) = phase else { return }
    beginRun(set, at: min(now(), endsAt), playsGo: true)
    scheduleTargetAlert()
  }

  func pause() {
    tick(inForeground: true)
    guard case .running(let run) = phase else { return }
    let date = now()
    phase = .paused(elapsed: run.elapsed(at: date), pausedAt: date, run: run)
    keepAwake(false)
    notifications?.cancelSetTarget()
  }

  func resume() {
    guard case .paused(_, let pausedAt, var run) = phase else { return }
    run.accumulatedPause += max(0, now().timeIntervalSince(pausedAt))
    phase = .running(run)
    keepAwake(true)
    scheduleTargetAlert()
  }

  func elapsed(at date: Date) -> Int {
    switch phase {
    case .idle, .getReady: 0
    case .running(let run): Int(run.elapsed(at: date))
    case .paused(let elapsed, _, _): Int(elapsed)
    }
  }

  func badgeTime(at date: Date) -> String? {
    switch phase {
    case .idle:
      return nil
    case .getReady(let deadline, _):
      let remaining = countdown(endingAt: deadline, at: date)
      return remaining > 0
        ? "Ready · \(remaining)"
        : GymTimeFormatter.formatSeconds(
          max(0, Int(date.timeIntervalSince(deadline))))
    case .running:
      return GymTimeFormatter.formatSeconds(elapsed(at: date))
    case .paused:
      return "Paused · \(GymTimeFormatter.formatSeconds(elapsed(at: date)))"
    }
  }

  func stopAndLog() -> Completion? {
    tick(inForeground: true)
    switch phase {
    case .idle, .getReady:
      cancel()
      return nil
    case .running, .paused:
      let seconds = elapsed(at: now())
      cancel()
      return seconds >= 3 ? .log(seconds: seconds) : .fill(seconds: seconds)
    }
  }

  func cancel() {
    guard phase != .idle else { return }
    phase = .idle
    keepAwake(false)
    notifications?.cancelSetTarget()
  }

  func scheduleTargetAlert() {
    let deadline: Date?
    switch phase {
    case .getReady(let endsAt, let set):
      deadline = set.targetSeconds.map { endsAt.addingTimeInterval(Double($0)) }
    case .running(let run):
      deadline = run.targetAt
    case .idle, .paused:
      deadline = nil
    }
    if let deadline, deadline > now(), let set {
      notifications?.scheduleSetTarget(at: deadline, exercise: set.exerciseName)
    }
  }

  private func beginRun(_ set: TimedSet, at date: Date, playsGo: Bool) {
    phase = .running(Run(startedAt: date, set: set))
    if playsGo { feedback(.go) }
  }
}
