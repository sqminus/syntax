import Foundation

enum WatchHealthStop: Equatable {
  case save
  case discard
}

enum WatchHealthStartAction: Equatable {
  case start
  case ignore
  case replace
}

enum WatchHealthPhase: Equatable {
  case idle
  case starting(sessionId: String)
  case running(sessionId: String, watchWorkoutId: String)
  case stopping(sessionId: String, stop: WatchHealthStop)
}

struct WatchHealthLifecycle: Equatable {
  private(set) var phase: WatchHealthPhase = .idle
  private(set) var generation = 0

  var sessionId: String? {
    switch phase {
    case .idle: nil
    case .starting(let sessionId), .running(let sessionId, _), .stopping(let sessionId, _):
      sessionId
    }
  }

  var watchWorkoutId: String? {
    if case .running(_, let watchWorkoutId) = phase { return watchWorkoutId }
    return nil
  }

  var isCollecting: Bool {
    switch phase {
    case .starting, .running: true
    case .idle, .stopping: false
    }
  }

  mutating func requestStart(sessionId: String) -> WatchHealthStartAction {
    let trimmed = sessionId.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return .ignore }
    switch phase {
    case .starting(let current) where current == trimmed: return .ignore
    case .running(let current, _) where current == trimmed: return .ignore
    case .idle:
      generation += 1
      phase = .starting(sessionId: trimmed)
      return .start
    case .starting, .running, .stopping:
      generation += 1
      phase = .starting(sessionId: trimmed)
      return .replace
    }
  }

  mutating func markRunning(sessionId: String, watchWorkoutId: String, generation: Int) -> Bool {
    guard generation == self.generation else { return false }
    guard case .starting(let current) = phase, current == sessionId else { return false }
    let trimmed = watchWorkoutId.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return false }
    phase = .running(sessionId: sessionId, watchWorkoutId: trimmed)
    return true
  }

  mutating func markFailed(sessionId: String, generation: Int) {
    guard generation == self.generation else { return }
    guard case .starting(let current) = phase, current == sessionId else { return }
    phase = .idle
  }

  mutating func requestStop(_ stop: WatchHealthStop) -> (stop: WatchHealthStop, generation: Int)? {
    switch phase {
    case .idle, .stopping:
      return nil
    case .starting(let sessionId), .running(let sessionId, _):
      generation += 1
      phase = .stopping(sessionId: sessionId, stop: stop)
      return (stop, generation)
    }
  }

  mutating func markStopped(generation: Int) {
    guard generation == self.generation else { return }
    if case .stopping = phase { phase = .idle }
  }

  func finishSummary(
    startedAt: Date?, endedAt: Date, averageHeartRate: Int?, activeCalories: Int?
  ) -> WatchFinishSummary? {
    guard let watchWorkoutId else { return nil }
    return WatchFinishSummary(
      watchWorkoutId: watchWorkoutId,
      startedAt: startedAt.map(WatchProtocolCodec.epochSeconds),
      endedAt: WatchProtocolCodec.epochSeconds(endedAt),
      averageHeartRate: WatchHeartRateDisplay.beatsPerMinute(averageHeartRate),
      activeCalories: activeCalories.flatMap { $0 > 0 ? $0 : nil })
  }
}

enum WatchHeartRateDisplay {
  static let glyph = "♥"
  static let minimumBPM = 30
  static let maximumBPM = 240

  static func beatsPerMinute(_ raw: Int?) -> Int? {
    guard let raw, (minimumBPM...maximumBPM).contains(raw) else { return nil }
    return raw
  }

  static func beatsPerMinute(_ raw: Double?) -> Int? {
    guard let raw, raw.isFinite else { return nil }
    return beatsPerMinute(Int(raw.rounded()))
  }

  static func label(_ bpm: Int?) -> String? {
    guard let bpm = beatsPerMinute(bpm) else { return nil }
    return "\(glyph) \(bpm)"
  }
}

enum HealthKitWriteOwner: Equatable {
  case phone
  case watch(workoutId: String)

  static func resolve(watchWorkoutId: String?) -> Self {
    let trimmed = watchWorkoutId?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    return trimmed.isEmpty ? .phone : .watch(workoutId: trimmed)
  }

  var phoneShouldWrite: Bool { self == .phone }
}
