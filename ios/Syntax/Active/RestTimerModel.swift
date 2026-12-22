import Foundation

protocol RestDurationStoring {
  func duration(for exercise: String) -> Int?
  func setDuration(_ seconds: Int, for exercise: String)
  var defaultDuration: Int { get }
}

extension RestDurationStoring {
  var defaultDuration: Int { RestDuration.fallback }
}

@MainActor
func restSeconds(
  _ exerciseIndex: UInt32, _ document: DocumentView?,
  durations: any RestDurationStoring = RestSettingsStore()
) -> TimeInterval {
  guard let name = document?.exercises.first(where: { $0.index == exerciseIndex })?.name else {
    return TimeInterval(durations.defaultDuration)
  }
  return TimeInterval(durations.duration(for: name) ?? durations.defaultDuration)
}

struct RestInterval: Equatable {
  let endsAt: Date
  let totalSeconds: Int

  var startedAt: Date { endsAt - Double(totalSeconds) }

  func adjusted(by seconds: Int) -> Self {
    let total = max(RestDuration.minimum, totalSeconds + seconds)
    return Self(endsAt: endsAt + Double(total - totalSeconds), totalSeconds: total)
  }

  func fillProgress(at date: Date) -> Double {
    let span = Double(max(totalSeconds, 1))
    return min(1, max(0, date.timeIntervalSince(startedAt) / span))
  }
}

@MainActor @Observable final class RestTimerModel {
  enum Cue: Equatable {
    case warning
    case completed

    @MainActor func play() { RestHaptics.play(self) }
  }

  private(set) var deadline: Date?
  private(set) var endedDeadline: Date?
  private(set) var exercise: String?
  private(set) var rememberedDuration = RestDuration.fallback
  private var adoptedInterval: RestInterval?
  @ObservationIgnored private var warningArmed = false
  private let durations: any RestDurationStoring
  private let notifications: RestNotifications
  private let now: () -> Date
  private let feedback: @MainActor (Cue) -> Void

  var promptDeadline: Date? { deadline ?? endedDeadline }

  init(
    durations: any RestDurationStoring = RestSettingsStore(),
    notifications: RestNotifications,
    now: @escaping () -> Date = Date.init,
    feedback: @escaping @MainActor (Cue) -> Void = { $0.play() }
  ) {
    self.durations = durations
    self.notifications = notifications
    self.now = now
    self.feedback = feedback
  }

  func start(for exercise: String) async {
    let seconds = storedSeconds(for: exercise)
    let deadline = WorkoutClock.restDeadline(startedAt: now(), duration: Double(seconds))
    await adopt(deadline: deadline, exercise: exercise, totalSeconds: seconds)
  }

  func adopt(
    deadline: Date, exercise: String, totalSeconds: Int? = nil, inForeground: Bool = true
  ) async {
    let interval = RestInterval(
      endsAt: deadline, totalSeconds: totalSeconds ?? storedSeconds(for: exercise))
    guard adoptedInterval != interval || self.exercise != exercise else {
      tick(inForeground: inForeground)
      return
    }
    let continuing = self.deadline != nil && self.exercise == exercise
    if self.deadline != nil { await notifications.skip() }
    adoptedInterval = interval
    rememberedDuration = interval.totalSeconds
    self.exercise = exercise
    self.deadline = deadline
    endedDeadline = nil
    armWarning(continuing: continuing)
    tick(inForeground: inForeground)
    let remaining = remaining(at: now())
    if remaining > 0 { await notifications.schedule(after: Double(remaining)) }
  }

  func remaining(at date: Date) -> Int {
    deadline.map { WorkoutClock.remainingRestSeconds(deadline: $0, now: date) } ?? 0
  }

  func progress(at date: Date) -> Double {
    guard deadline != nil, let adoptedInterval else { return 0 }
    return adoptedInterval.fillProgress(at: date)
  }

  func adjust(by seconds: Int) async {
    guard let deadline, let exercise else { return }
    let interval = RestInterval(endsAt: deadline, totalSeconds: rememberedDuration)
      .adjusted(by: seconds)
    durations.setDuration(interval.totalSeconds, for: exercise)
    await adopt(deadline: interval.endsAt, exercise: exercise, totalSeconds: interval.totalSeconds)
  }

  func acknowledgeEnded() {
    endedDeadline = nil
  }

  func skip() async {
    deadline = nil
    endedDeadline = nil
    adoptedInterval = nil
    warningArmed = false
    await notifications.skip()
  }

  func tick(inForeground: Bool) {
    guard let deadline else { return }
    let seconds = remaining(at: now())
    if seconds > 0 {
      fireWarningIfNeeded(remaining: seconds, inForeground: inForeground)
      return
    }
    endedDeadline = deadline
    self.deadline = nil
    warningArmed = false
    if inForeground { feedback(.completed) }
    notifications.ended(inForeground: inForeground)
  }

  private func armWarning(continuing: Bool) {
    let seconds = remaining(at: now())
    if continuing {
      if seconds > RestRhythm.warningSeconds { warningArmed = true }
      return
    }
    warningArmed = seconds > RestRhythm.warningSeconds
  }

  private func fireWarningIfNeeded(remaining seconds: Int, inForeground: Bool) {
    guard inForeground, warningArmed, seconds <= RestRhythm.warningSeconds else { return }
    warningArmed = false
    feedback(.warning)
  }

  private func storedSeconds(for exercise: String) -> Int {
    max(RestDuration.minimum, durations.duration(for: exercise) ?? durations.defaultDuration)
  }
}
