import Foundation

extension ExerciseCategory {
  /// The most common category among named exercises, or nil when none is in the catalog.
  static func dominant(
    _ names: [String], lookup: [String: ExerciseCategory] = bundledLookup
  ) -> ExerciseCategory? {
    var tally: [ExerciseCategory: Int] = [:]
    var firstSeen: [ExerciseCategory] = []
    for name in names {
      guard let category = lookup[key(name)] else { continue }
      if tally[category] == nil { firstSeen.append(category) }
      tally[category, default: 0] += 1
    }
    // Ties go to the earliest exercise, which usually leads the session.
    return firstSeen.max { (tally[$0] ?? 0) < (tally[$1] ?? 0) }
  }

  static func lookup(_ catalog: [CatalogExercise]) -> [String: ExerciseCategory] {
    var map: [String: ExerciseCategory] = [:]
    for exercise in catalog where map[key(exercise.name)] == nil {
      map[key(exercise.name)] = ExerciseCategory(exercise)
    }
    return map
  }

  static let bundledLookup = lookup(ExerciseCatalog.bundled)

  static func named(
    _ name: String, lookup: [String: ExerciseCategory] = bundledLookup
  ) -> ExerciseCategory? {
    lookup[key(name)]
  }

  private static func key(_ name: String) -> String {
    ExerciseCatalog.key(name)
  }
}
