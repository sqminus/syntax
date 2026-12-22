import Foundation

enum SessionClock {
  static let pausedLabel = "paused"

  /// The first logged set starts the clock. A later set keeps that instant.
  static func startInstant(existing: Date?, loggedAt: Date) -> Date {
    existing ?? loggedAt
  }

  static func label(startedAt: Date?, now: Date) -> String {
    guard let startedAt else { return pausedLabel }
    return elapsed(since: startedAt, now: now)
  }

  static func elapsed(since start: Date, now: Date) -> String {
    let seconds = WorkoutClock.elapsedSeconds(startedAt: start, now: now)
    return String(format: "%02d:%02d:%02d", seconds / 3600, (seconds / 60) % 60, seconds % 60)
  }

  /// Bar clock: `12:34`, growing to `1:02:03` past the hour.
  static func compact(since start: Date, now: Date) -> String {
    let seconds = WorkoutClock.elapsedSeconds(startedAt: start, now: now)
    let hours = seconds / 3600
    if hours > 0 {
      return String(format: "%d:%02d:%02d", hours, (seconds / 60) % 60, seconds % 60)
    }
    return String(format: "%d:%02d", seconds / 60, seconds % 60)
  }
}
