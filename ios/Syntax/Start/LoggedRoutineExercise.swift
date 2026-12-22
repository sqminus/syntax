import Foundation

extension NextWorkoutExercise {
  init(logged exercise: ExerciseRecord) {
    name = exercise.name.trimmingCharacters(in: .whitespacesAndNewlines)
    let sets = exercise.sets.filter { !$0.warmup }
    guard let first = sets.first, let measure = Self.routineMeasure(first),
      sets.dropFirst().allSatisfy({ Self.routineMeasure($0) == measure })
    else { return }
    target = "\(sets.count)×\(measure)"
  }

  private static func routineMeasure(_ set: SetRecord) -> String? {
    switch set.body {
    case .distance(let distance), .cardio(let distance, _, nil):
      distance
    case .cardio(let distance, _, .some(let load)):
      "\(distance) @ \(load.weight)\(load.unit == .kg ? "kg" : "lb")"
    case .timed(let duration):
      GymTimeFormatter.totalSeconds(from: duration).map(GymTimeFormatter.formatSeconds)
    default:
      nil
    }
  }
}
