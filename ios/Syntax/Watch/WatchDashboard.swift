import Foundation

enum WatchCrownFocus: Equatable {
  case weight
  case reps
  case duration
  case distance
}

enum WatchSetDot: Equatable {
  case completed
  case current
  case remaining
}

enum WatchRestHaptic: Equatable {
  case warning
  case completed
  case personalRecord
}

struct WatchPRMoment: Equatable {
  private(set) var seenToken: String?
  private(set) var flashing = false
  private(set) var generation = 0

  mutating func consider(token: String?) -> Bool {
    guard let token, !token.isEmpty, token != seenToken else { return false }
    seenToken = token
    generation += 1
    flashing = true
    return true
  }

  mutating func endFlash(generation: Int) {
    guard generation == self.generation else { return }
    flashing = false
  }

  mutating func reset() {
    seenToken = nil
    flashing = false
  }
}

enum WatchDashboard {
  static let warningSeconds = 10

  static func setDots(completedSets: Int, targetSets: Int) -> [WatchSetDot] {
    let done = max(0, completedSets)
    let planned = max(0, targetSets)
    let total = max(planned, done + 1)
    return (0..<total).map { index in
      if index < done { return .completed }
      if index == done { return .current }
      return .remaining
    }
  }

  static func restClock(_ seconds: Int) -> String {
    let value = max(0, seconds)
    return String(format: "%d:%02d", value / 60, value % 60)
  }

  static func restRingProgress(remaining: Int, total: Int) -> Double {
    guard total > 0 else { return 0 }
    return min(1, max(0, Double(remaining) / Double(total)))
  }

  static func restTotalSeconds(remaining: Int, planned: Int, previousTotal: Int) -> Int {
    max(remaining, planned, previousTotal, 1)
  }

  static func restCue(
    previousRemaining: Int, remaining: Int, warningArmed: Bool, skipped: Bool
  ) -> WatchRestHaptic? {
    if remaining == 0 {
      guard previousRemaining > 0, !skipped else { return nil }
      return .completed
    }
    guard warningArmed, remaining <= warningSeconds, previousRemaining > warningSeconds else {
      return nil
    }
    return .warning
  }

  static func warningArmed(remaining: Int, continuing: Bool, previouslyArmed: Bool) -> Bool {
    if continuing {
      return remaining > warningSeconds ? true : previouslyArmed
    }
    return remaining > warningSeconds
  }
}

struct WatchHeroField: Equatable, Identifiable {
  var focus: WatchCrownFocus
  var text: String
  var id: WatchCrownFocus { focus }
}

enum WatchHeroLayout: Equatable {
  case load(weight: WatchHeroField, reps: WatchHeroField)
  case bodyweight(reps: WatchHeroField)
  case timed(duration: WatchHeroField)
  case distance(distance: WatchHeroField, duration: WatchHeroField?, weight: WatchHeroField?)

  var fields: [WatchHeroField] {
    switch self {
    case .load(let weight, let reps): [weight, reps]
    case .bodyweight(let reps): [reps]
    case .timed(let duration): [duration]
    case .distance(let distance, let duration, let weight):
      [distance, duration, weight].compactMap { $0 }
    }
  }
}

enum WatchWorkoutPage: Int, Hashable, Equatable {
  case dashboard = 0
  case finish = 1
}

enum WatchHeroInk: Equatable {
  case primary
  case placeholder
  case focused
}

struct WatchHeroLook: Equatable {
  var ink: WatchHeroInk
  var focused: Bool
  var showsUnderline: Bool
}

struct WatchRestChrome: Equatable {
  var ringPadding: Double
  var ringStroke: Double
  var controlsBottomInset: Double
  var controlsHorizontalInset: Double
  var clockSize: Double
}

extension WatchDashboard {
  static let emptyWeightGlyph = "—"
  static let bodyweightGlyph = "BW"
  static let logSetWidth = 68.0
  static let logSetHeight = 36.0
  static let finishSwipeDistance = 24.0
  static let restRingStroke = 3.5

  static func showsFinishPage(hasActiveWorkout: Bool) -> Bool {
    hasActiveWorkout
  }

  static func isPlaceholderHero(_ text: String) -> Bool {
    text == emptyWeightGlyph || text == bodyweightGlyph || text.isEmpty
  }

  static func heroLook(text: String, focused: Bool) -> WatchHeroLook {
    if focused {
      return WatchHeroLook(ink: .focused, focused: true, showsUnderline: false)
    }
    if isPlaceholderHero(text) {
      return WatchHeroLook(ink: .placeholder, focused: false, showsUnderline: false)
    }
    return WatchHeroLook(ink: .primary, focused: false, showsUnderline: false)
  }

  static func pageAfterSwipe(
    current: WatchWorkoutPage, translationX: Double, hasActiveWorkout: Bool
  ) -> WatchWorkoutPage {
    guard showsFinishPage(hasActiveWorkout: hasActiveWorkout) else { return .dashboard }
    if current == .dashboard, translationX <= -finishSwipeDistance { return .finish }
    if current == .finish, translationX >= finishSwipeDistance { return .dashboard }
    return current
  }

  static func restChrome(width: Double, height: Double) -> WatchRestChrome {
    let compact = min(width, height) < 180
    let ringPadding = 1.5
    let clearance = compact ? 18.0 : 20.0
    return WatchRestChrome(
      ringPadding: ringPadding,
      ringStroke: restRingStroke,
      controlsBottomInset: ringPadding + restRingStroke + clearance,
      controlsHorizontalInset: compact ? 14 : 18,
      clockSize: compact ? 38 : 42)
  }

  static let prFlashSeconds = 1.0

  static func showsRestPreview(remainingSeconds: Int) -> Bool {
    remainingSeconds >= 1 && remainingSeconds <= warningSeconds
  }

  static func restPreview(remainingSeconds: Int, snapshot: WatchWorkoutSnapshot?) -> String? {
    guard showsRestPreview(remainingSeconds: remainingSeconds), let snapshot else { return nil }
    if let derived = nextSetLine(from: snapshot) { return derived }
    if let preview = snapshot.nextSetPreview, !preview.isEmpty { return preview }
    return nil
  }

  static func nextSetLine(from snapshot: WatchWorkoutSnapshot) -> String? {
    guard let next = nextSet(in: snapshot) else { return nil }
    return previewLine(for: next)
  }

  static func nextSet(in snapshot: WatchWorkoutSnapshot) -> WatchExerciseSnapshot? {
    let current = snapshot.currentExercise
    if current.completedSets < current.targetSets { return current }
    return snapshot.orderedExercises.first { $0.index > current.index }
  }

  static func previewLine(for exercise: WatchExerciseSnapshot) -> String {
    "\(shortName(exercise.name)) · \(measure(exercise))"
  }

  static func shortName(_ name: String) -> String {
    let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
    return trimmed.split(separator: " ").first.map(String.init) ?? trimmed
  }

  static func measure(_ exercise: WatchExerciseSnapshot) -> String {
    switch exercise.resolvedKind {
    case .bodyweight:
      return "\(bodyweightGlyph)×\(exercise.reps ?? 0)"
    case .timed:
      let seconds = exercise.durationSeconds ?? 0
      return WatchDurationText.display(seconds: seconds)
    case .distance:
      if let value = exercise.distanceValue {
        return WatchDistanceText.format(value, unit: exercise.distanceUnit ?? .km)
      }
      return exercise.distance ?? ""
    case .load:
      let weight = exercise.weight.map(compactWeight) ?? emptyWeightGlyph
      return "\(weight)×\(exercise.reps ?? 0)"
    }
  }

  static func compactWeight(_ value: Double) -> String {
    value == value.rounded() ? String(Int(value)) : String(format: "%.1f", value)
  }
}
