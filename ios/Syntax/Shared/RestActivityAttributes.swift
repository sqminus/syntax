import ActivityKit
import AppIntents
import Foundation

struct RestActivityAttributes: ActivityAttributes, Hashable {
  let sessionID: UUID

  struct ContentState: Codable, Hashable {
    var exerciseName: String
    var setProgress: String = ""
    var nextSetPreview: String = ""
    var restExerciseName: String? = nil
    var sessionStartedAt: Date
    var phase: Phase

    var restDeadline: Date? {
      switch phase {
      case .resting(_, let end, _), .restDone(let end): end
      case .lifting, .holding: nil
      }
    }

    func restFillProgress(at date: Date) -> Double {
      guard case .resting(let start, let end, let total) = phase, total > 0 else { return 0 }
      let span = Double(total)
      let elapsed = date.timeIntervalSince(min(start, end))
      return min(1, max(0, elapsed / span))
    }

    var staleDate: Date? {
      switch phase {
      case .lifting, .holding(.paused, _): nil
      case .resting(_, let end, _), .holding(.getReady(let end), _): end
      case .holding(.running(_, let target), _): target
      case .restDone(let end): end.addingTimeInterval(Self.handoffDuration)
      }
    }

    func displayedPhase(isStale: Bool) -> Phase {
      guard isStale else { return phase }
      switch phase {
      case .resting(_, let end, _):
        return .restDone(endedAt: end)
      case .restDone:
        return .lifting(sessionStartedAt: sessionStartedAt)
      case .holding(.getReady(let end), let target):
        return .holding(
          status: .running(effectiveStart: end, targetAt: target.map { end + Double($0) }),
          targetSeconds: target)
      default:
        return phase
      }
    }

    static let handoffDuration: TimeInterval = 30
  }

  enum Phase: Codable, Hashable {
    case lifting(sessionStartedAt: Date)
    case resting(startedAt: Date, endsAt: Date, totalSeconds: Int)
    case holding(status: HoldStatus, targetSeconds: Int?)
    case restDone(endedAt: Date)
  }

  enum HoldStatus: Codable, Hashable {
    case getReady(endsAt: Date)
    case running(effectiveStart: Date, targetAt: Date?)
    case paused(elapsedSeconds: Int)
  }

  static func workoutURL(sessionID: UUID) -> URL? {
    URL(string: "syntax-workout://session/\(sessionID.uuidString)")
  }
}

enum LiveWorkoutAction {
  case adjustRest(Int)
  case skipRest
  case toggleHoldPause
  case logHold
}

protocol WorkoutLiveIntent: LiveActivityIntent {
  var sessionID: String { get }
  var action: LiveWorkoutAction { get }
}

extension WorkoutLiveIntent {
  static var openAppWhenRun: Bool { false }

  @MainActor func perform() async throws -> some IntentResult {
    if let id = UUID(uuidString: sessionID) {
      await LiveWorkoutBridge.perform(action, sessionID: id)
    }
    return .result()
  }
}

struct AdjustRestLiveIntent: WorkoutLiveIntent {
  static let title: LocalizedStringResource = "Adjust rest"
  static let isDiscoverable = false

  @Parameter(title: "Workout session") var sessionID: String
  @Parameter(title: "Seconds") var deltaSeconds: Int

  var action: LiveWorkoutAction { .adjustRest(deltaSeconds) }

  init() {}
  init(deltaSeconds: Int, sessionID: UUID) {
    self.sessionID = sessionID.uuidString
    self.deltaSeconds = deltaSeconds
  }
}

struct SkipRestLiveIntent: WorkoutLiveIntent {
  static let title: LocalizedStringResource = "Skip rest"
  static let isDiscoverable = false

  @Parameter(title: "Workout session") var sessionID: String
  var action: LiveWorkoutAction { .skipRest }

  init() {}
  init(sessionID: UUID) { self.sessionID = sessionID.uuidString }
}

struct ToggleSetHoldPauseIntent: WorkoutLiveIntent {
  static let title: LocalizedStringResource = "Pause or resume hold"
  static let isDiscoverable = false

  @Parameter(title: "Workout session") var sessionID: String
  var action: LiveWorkoutAction { .toggleHoldPause }

  init() {}
  init(sessionID: UUID) { self.sessionID = sessionID.uuidString }
}

struct StopAndLogSetHoldIntent: WorkoutLiveIntent {
  static let title: LocalizedStringResource = "Log hold"
  static let isDiscoverable = false

  @Parameter(title: "Workout session") var sessionID: String
  var action: LiveWorkoutAction { .logHold }

  init() {}
  init(sessionID: UUID) { self.sessionID = sessionID.uuidString }
}
