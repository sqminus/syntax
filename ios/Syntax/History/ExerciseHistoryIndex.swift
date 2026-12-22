import Foundation
import Observation

struct ExerciseBests: Equatable, Sendable {
  var maxWeight: Double = 0
  var maxWeightTimesReps: Double = 0
  var maxWeightReps: UInt32 = 0
  private var performances: [SetPerformance.Kind: SetPerformance] = [:]

  init(maxWeight: Double = 0, maxWeightTimesReps: Double = 0, maxWeightReps: UInt32 = 0) {
    self.maxWeight = maxWeight
    self.maxWeightTimesReps = maxWeightTimesReps
    self.maxWeightReps = maxWeightReps
  }

  func isBeaten(by performance: SetPerformance) -> Bool {
    if case .strength(let set) = performance {
      return maxWeight > 0
        && WorkoutWorkingLoad.beats(
          weight: set.kilograms, reps: set.reps, priorWeight: maxWeight, priorReps: maxWeightReps)
    }
    return performances[performance.kind].map { performance.beats($0) } ?? false
  }

  mutating func record(_ performance: SetPerformance) {
    if case .strength(let set) = performance {
      if maxWeight == 0 || isBeaten(by: performance) {
        maxWeight = set.kilograms
        maxWeightReps = set.reps
      }
      maxWeightTimesReps = max(maxWeightTimesReps, set.kilograms * Double(set.reps))
    } else if performances[performance.kind] == nil || isBeaten(by: performance) {
      performances[performance.kind] = performance
    }
  }

  func bestPerformance(for kind: SetPerformance.Kind) -> SetPerformance? {
    if kind == .strength {
      return SetPerformance.strengthBest(kilograms: maxWeight, reps: maxWeightReps)
    }
    return performances[kind]
  }
}

enum ExerciseHistoryLookup {
  struct IndexedSession: Equatable, Sendable {
    var exercises: [ExerciseRecord]
    var headingDay: String?
    var title = ""
    var fileName: String?
  }

  static func orderedSessions(_ loaded: [HistoryWorkout]) -> [IndexedSession] {
    sessions(in: HistoryListModel.ordered(loaded))
  }

  static func sessions(in ordered: [HistoryWorkout]) -> [IndexedSession] {
    ordered.compactMap { workout in
      guard let exercises = workout.parsed?.exercises else { return nil }
      return IndexedSession(
        exercises: exercises, headingDay: workout.headingDate, title: workout.title,
        fileName: workout.fileName)
    }
  }

  static func orderedExercises(_ loaded: [HistoryWorkout]) -> [[ExerciseRecord]] {
    orderedSessions(loaded).map(\.exercises)
  }

  static func occurrence(of exercise: ExerciseRecord, in exercises: [ExerciseRecord]) -> Int {
    let name = key(exercise.name)
    return exercises.prefix { $0.index != exercise.index }
      .count { key($0.name) == name } + 1
  }

  /// `warmupAt` reports warmup status for rows beyond `exercise.sets`, i.e. unlogged
  /// drafts, which the exercise record itself can't answer.
  static func workingSetNumber(
    at row: Int, in exercise: ExerciseRecord, warmupAt: (Int) -> Bool = { _ in false }
  ) -> Int {
    var count = 0
    for index in 0..<max(0, row) {
      let warmup = exercise.sets.focusElement(at: index)?.warmup ?? warmupAt(index)
      if !warmup { count += 1 }
    }
    return count + 1
  }

  static func previousWorkingSet(
    at row: Int, in exercise: ExerciseRecord, previousSets: [SetRecord],
    warmupAt: (Int) -> Bool = { _ in false }
  ) -> SetRecord? {
    guard row >= 0 else { return nil }
    let warmup = exercise.sets.focusElement(at: row)?.warmup ?? warmupAt(row)
    guard !warmup else { return nil }
    let number = workingSetNumber(at: row, in: exercise, warmupAt: warmupAt)
    return previousSets.focusElement(at: number - 1)
  }

  static func previousSessionSets(
    in workoutsNewestFirst: [[ExerciseRecord]],
    exerciseName: String,
    occurrence: Int
  ) -> [SetRecord] {
    let name = exerciseName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    guard !name.isEmpty, occurrence > 0 else { return [] }
    for workout in workoutsNewestFirst {
      let matches = workout.filter { $0.name.lowercased() == name }
      guard matches.count >= occurrence else { continue }
      let sets = matches[occurrence - 1].sets.filter { !$0.warmup }
      if sets.isEmpty { continue }
      return sets
    }
    return []
  }

  static func bests(in workouts: [[ExerciseRecord]]) -> [String: ExerciseBests] {
    var found: [String: ExerciseBests] = [:]
    for workout in workouts {
      for exercise in workout {
        record(exercise, into: &found)
      }
    }
    return found
  }

  static func key(_ name: String) -> String {
    name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
  }

  static func canonicalKey(_ name: String) -> String {
    key(ExerciseCatalog.bundledNames.entry(named: name)?.name ?? name)
  }

  private static func record(
    _ exercise: ExerciseRecord, into found: inout [String: ExerciseBests]
  ) {
    let name = key(exercise.name)
    for set in exercise.sets {
      guard let performance = SetPerformance(set) else { continue }
      found[name, default: ExerciseBests()].record(performance)
    }
  }
}

/// Indexed past workouts used by Train, active workouts and Library.
@Observable
final class ExerciseHistoryIndex {
  private var data = ExerciseHistoryData()
  private(set) var generation = 0
  private(set) var isLoaded = false
  private var loadGeneration = 0

  var workoutsNewestFirst: [[ExerciseRecord]] { data.workouts }
  var previousSets: PreviousExerciseSets { data.previousSets }
  var sessionsNewestFirst: [ExerciseHistoryLookup.IndexedSession] { data.sessions }
  var bestsByName: [String: ExerciseBests] { data.bests }
  var usedNames: [String] { data.usedNames }
  var loggedNames: Set<String> { data.loggedNames }

  @MainActor
  func install(_ data: ExerciseHistoryData, loaded: Bool) {
    self.data = data
    isLoaded = loaded
    generation += 1
  }

  @MainActor
  func load(vaultURL: URL?) async {
    loadGeneration += 1
    let request = loadGeneration
    let index = VaultWorkoutIndex()
    index.select(vaultURL)
    await index.refresh()
    guard !Task.isCancelled, request == loadGeneration else { return }
    install(index.snapshot?.exercises ?? ExerciseHistoryData(), loaded: index.snapshot != nil)
  }

  func previousSessionSets(for name: String, occurrence: Int = 1) -> [SetRecord] {
    data.previousSets.sets(for: name, occurrence: occurrence)
  }

  func bests(for exerciseName: String) -> ExerciseBests? {
    data.bests[ExerciseHistoryLookup.key(exerciseName)]
      ?? data.bests[ExerciseHistoryLookup.canonicalKey(exerciseName)]
  }

  func libraryHistory(named name: String, exercise: CatalogExercise?) -> IndexedLibraryHistory {
    if let exercise { return libraryHistory(for: exercise) }
    return data.library.history(named: name)
  }

  func libraryHistory(for exercise: CatalogExercise) -> IndexedLibraryHistory {
    data.library.history(for: exercise)
  }

  @MainActor
  func customLibraryHistory(for exercise: CatalogExercise) async -> IndexedLibraryHistory? {
    let generation = generation
    let library = data.library
    let result = await Task.detached(priority: .utility) {
      library.history(for: exercise)
    }.value
    guard !Task.isCancelled, generation == self.generation else { return nil }
    return result
  }
}
