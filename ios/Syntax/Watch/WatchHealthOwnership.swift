import Foundation

/// Remembers that Apple Watch already recorded this session in HealthKit.
final class WatchHealthOwnership {
  static let shared = WatchHealthOwnership()

  private var workoutIds: [String: String] = [:]

  func record(sessionId: String, watchWorkoutId: String) {
    let trimmed = watchWorkoutId.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !sessionId.isEmpty, !trimmed.isEmpty else { return }
    workoutIds[sessionId] = trimmed
  }

  func workoutId(for sessionId: String) -> String? {
    workoutIds[sessionId]
  }

  func clear(sessionId: String) {
    workoutIds[sessionId] = nil
  }
}
