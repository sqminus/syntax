import Foundation

/// Repeated headings read `Run 1`, `Run 2` in file order; a single heading keeps its name.
enum SegmentName {
  static func label(for exercise: ExerciseRecord, in exercises: [ExerciseRecord]) -> String {
    let key = ExerciseCatalog.key(exercise.name)
    let same = exercises.filter { ExerciseCatalog.key($0.name) == key }.map(\.index).sorted()
    guard same.count > 1, let place = same.firstIndex(of: exercise.index) else {
      return ExerciseCatalog.localizedTitle(for: exercise.name)
    }
    return "\(ExerciseCatalog.localizedTitle(for: exercise.name)) \(place + 1)"
  }
}
