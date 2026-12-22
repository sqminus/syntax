import Foundation

struct PreviousExerciseSets: Equatable, Sendable {
  var exact: [String: [Int: [SetRecord]]] = [:]
  var canonical: [String: [Int: [SetRecord]]] = [:]

  func sets(for name: String, occurrence: Int) -> [SetRecord] {
    let key = ExerciseHistoryLookup.key(name)
    guard !key.isEmpty, occurrence > 0 else { return [] }
    return exact[key]?[occurrence]
      ?? canonical[ExerciseHistoryLookup.canonicalKey(name)]?[occurrence] ?? []
  }
}

struct ExerciseHistoryData: Sendable {
  var sessions: [ExerciseHistoryLookup.IndexedSession] = []
  var previousSets = PreviousExerciseSets()
  var workouts: [[ExerciseRecord]] = []
  var bests: [String: ExerciseBests] = [:]
  var usedNames: [String] = []
  var loggedNames: Set<String> = []
  var library = LibraryHistoryIndex()

  init() {}

  init(sessions: [ExerciseHistoryLookup.IndexedSession]) {
    self.sessions = sessions
    workouts = sessions.map(\.exercises)
    var spellings = Set<String>()
    var names: [String: String] = [:]
    var canonicalWorkouts: [[ExerciseRecord]] = []
    var libraryBuilder = LibraryHistoryIndex.Builder()
    for (offset, session) in sessions.enumerated() {
      var exactCounts: [String: Int] = [:]
      var canonicalCounts: [String: Int] = [:]
      var canonicalExercises: [ExerciseRecord] = []
      for exercise in session.exercises {
        if spellings.insert(exercise.name).inserted { usedNames.append(exercise.name) }
        if !exercise.sets.isEmpty { loggedNames.insert(exercise.name) }
        let exact = ExerciseHistoryLookup.key(exercise.name)
        let canonical = names[exercise.name] ?? ExerciseHistoryLookup.canonicalKey(exercise.name)
        names[exercise.name] = canonical
        exactCounts[exact, default: 0] += 1
        canonicalCounts[canonical, default: 0] += 1
        let working = exercise.sets.filter { !$0.warmup }
        Self.record(
          working, key: exact, occurrence: exactCounts[exact] ?? 0, into: &previousSets.exact)
        Self.record(
          working, key: canonical, occurrence: canonicalCounts[canonical] ?? 0,
          into: &previousSets.canonical)
        var canonicalExercise = exercise
        canonicalExercise.name = canonical
        canonicalExercises.append(canonicalExercise)
      }
      canonicalWorkouts.append(canonicalExercises)
      libraryBuilder.add(session, offset: offset, canonical: names)
    }
    let canonicalBests = ExerciseHistoryLookup.bests(in: canonicalWorkouts)
    bests = canonicalBests
    for (name, canonical) in names {
      bests[ExerciseHistoryLookup.key(name)] = canonicalBests[canonical]
    }
    library = libraryBuilder.build()
  }

  private static func record(
    _ sets: [SetRecord], key: String, occurrence: Int,
    into index: inout [String: [Int: [SetRecord]]]
  ) {
    guard !sets.isEmpty, index[key]?[occurrence] == nil else { return }
    index[key, default: [:]][occurrence] = sets
  }
}
