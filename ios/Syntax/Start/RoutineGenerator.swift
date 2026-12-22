import Foundation

enum RoutineGenerator {
  struct Plan: Equatable {
    var title: String
    var exerciseNames: [String]
  }

  static let displayOrder: [MuscleGroup] = [
    .core, .arms, .back, .legs, .chest, .shoulders,
  ]

  static let freestyleTitle = "Workout"

  static func ordered(_ selected: Set<MuscleGroup>) -> [MuscleGroup] {
    Self.displayOrder.filter { selected.contains($0) }
  }

  static func label(_ muscle: MuscleGroup) -> String {
    let raw = muscle.rawValue
    guard let first = raw.first else { return raw }
    return first.uppercased() + raw.dropFirst()
  }

  static func plan(muscles: [MuscleGroup], catalog: [CatalogExercise]) -> Plan {
    let ordered = Self.ordered(Set(muscles))
    guard !ordered.isEmpty else {
      return Plan(title: Self.freestyleTitle, exerciseNames: [])
    }
    let title = ordered.map(Self.label).joined(separator: " + ") + " day"
    return Plan(title: title, exerciseNames: Self.exerciseNames(ordered, catalog: catalog))
  }

  private static func exerciseNames(
    _ muscles: [MuscleGroup], catalog: [CatalogExercise]
  ) -> [String] {
    var seen = Set<String>()
    var names: [String] = []
    for muscle in muscles {
      for name in Self.picks(muscle, catalog: catalog) where seen.insert(name).inserted {
        names.append(name)
      }
    }
    return names
  }

  private static func picks(_ muscle: MuscleGroup, catalog: [CatalogExercise]) -> [String] {
    let group = catalog.filter { $0.muscleGroup == muscle }
    let compounds = group.filter { Self.role($0) == .compound }.prefix(Self.picksPerRole)
    let isolations = group.filter { Self.role($0) == .isolation }.prefix(Self.picksPerRole)
    return compounds.map(\.name) + isolations.map(\.name)
  }

  private static let picksPerRole = 2

  private static func role(_ exercise: CatalogExercise) -> MovementRole? {
    if exercise.type == .cardio { return nil }
    return Self.isIsolation(exercise) ? .isolation : .compound
  }

  // No compound flag in the catalog. A fly, curl, raise, or face pull is
  // single-joint even with a secondary muscle. An empty secondary list is the rest.
  private static func isIsolation(_ exercise: CatalogExercise) -> Bool {
    let name = exercise.name.lowercased()
    if Self.isolationNames.contains(where: { name.contains($0) }) { return true }
    return exercise.secondaryMuscles.isEmpty
  }

  private static let isolationNames = ["fly", "curl", "raise", "face pull"]
}

private enum MovementRole {
  case compound
  case isolation
}
