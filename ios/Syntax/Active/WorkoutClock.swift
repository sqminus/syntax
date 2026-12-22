import Foundation

enum WorkoutClock {
  static func restDeadline(startedAt: Date, duration: TimeInterval) -> Date {
    startedAt.addingTimeInterval(max(0, duration))
  }

  static func elapsedSeconds(startedAt: Date, now: Date) -> Int {
    max(0, Int(now.timeIntervalSince(startedAt).rounded(.down)))
  }

  static func remainingRestSeconds(deadline: Date, now: Date) -> Int {
    max(0, Int(deadline.timeIntervalSince(now).rounded(.up)))
  }

  static func restEnded(deadline: Date, now: Date) -> Bool {
    now >= deadline
  }

  static func duration(existing: String? = nil, elapsedSeconds: UInt32?) -> String {
    if let existing, !existing.isEmpty {
      return existing
    }
    guard let elapsedSeconds else { return "" }
    guard elapsedSeconds >= 60 else { return "\(elapsedSeconds)s" }
    let minutes = roundedMinutes(elapsedSeconds: elapsedSeconds)
    guard minutes >= 60 else { return "\(minutes)min" }
    return "\(minutes / 60)h\(minutes % 60)min"
  }

  static func roundedMinutes(elapsedSeconds: UInt32) -> Int {
    (Int(elapsedSeconds) + 59) / 60
  }
}
