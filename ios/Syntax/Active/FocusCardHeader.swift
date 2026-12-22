import SwiftUI

enum FocusExerciseStatus: String, Equatable {
  case ready
  case working
  case resting

  /// Rest is session-wide, so it wins over a started exercise while the bar is up.
  static func resolve(loggedSets: Int, resting: Bool) -> FocusExerciseStatus {
    if resting { return .resting }
    if loggedSets > 0 { return .working }
    return .ready
  }
}

struct FocusCardHeaderState: Equatable {
  var position: String
  var name: String
  var status: FocusExerciseStatus
  var sets: String
  var completed: Int
  var total: Int

  static func make(
    exercises: [ExerciseRecord],
    current: ExerciseRecord,
    targetSets: Int,
    resting: Bool
  ) -> FocusCardHeaderState {
    let completed = current.sets.count
    let total = max(targetSets, completed)
    let count = max(exercises.count, 1)
    return FocusCardHeaderState(
      position: "EXERCISE \(place(of: current, in: exercises)) OF \(count)",
      name: SegmentName.label(for: current, in: exercises),
      status: FocusExerciseStatus.resolve(loggedSets: completed, resting: resting),
      sets: "\(completed)/\(total) sets",
      completed: completed,
      total: total
    )
  }

  private static func place(of current: ExerciseRecord, in exercises: [ExerciseRecord]) -> Int {
    let index = exercises.firstIndex { $0.index == current.index } ?? 0
    return index + 1
  }
}
