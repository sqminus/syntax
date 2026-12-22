import Foundation

struct IndexedLibraryHistory: Sendable {
  var facts = LibraryHistoryFacts(sessionCount: 0, bestSet: nil)
  var recent: [LibrarySessionEntry] = []
}

struct LibraryHistoryIndex: Sendable {
  private var byName: [String: IndexedLibraryHistory] = [:]
  private var unresolved: [String: [Visit]] = [:]
  private var exactResolved: [String: [Visit]] = [:]

  func history(named name: String) -> IndexedLibraryHistory {
    byName[ExerciseHistoryLookup.canonicalKey(name)] ?? IndexedLibraryHistory()
  }

  func history(for exercise: CatalogExercise) -> IndexedLibraryHistory {
    let key = ExerciseHistoryLookup.key(exercise.name)
    if ExerciseCatalog.entry(named: exercise.name)?.name == exercise.name {
      return byName[key] ?? IndexedLibraryHistory()
    }

    let names = [exercise.name] + ExerciseNameIndex.aliases(for: exercise)
    let aliases = Set(names.map(ExerciseNameIndex.key))
    let visits = aliases.flatMap { unresolved[$0] ?? [] } + (exactResolved[key] ?? [])
    guard !visits.isEmpty else { return byName[key] ?? IndexedLibraryHistory() }
    var total = Accumulator()
    let grouped = Dictionary(grouping: visits, by: \.offset)
    for offset in grouped.keys.sorted() {
      guard let group = grouped[offset], let visit = group.first else { continue }
      let exercises = group.flatMap(\.exercises).sorted { $0.index < $1.index }
      total.add(visit.session, exercises: exercises, offset: offset)
    }
    return total.finished()
  }

  struct Builder {
    private var totals: [String: Accumulator] = [:]
    private var unresolved: [String: [Visit]] = [:]
    private var exactResolved: [String: [Visit]] = [:]

    mutating func add(
      _ session: ExerciseHistoryLookup.IndexedSession, offset: Int, canonical: [String: String]
    ) {
      var groups: [String: [ExerciseRecord]] = [:]
      var other: [String: [ExerciseRecord]] = [:]
      var resolved: [String: [ExerciseRecord]] = [:]
      for exercise in session.exercises where !exercise.sets.isEmpty {
        let exact = ExerciseHistoryLookup.key(exercise.name)
        guard !exact.isEmpty else { continue }
        groups[exact, default: []].append(exercise)
        if let key = canonical[exercise.name], key != exact {
          groups[key, default: []].append(exercise)
        }
        let key = canonical[exercise.name] ?? exact
        if key != exact || ExerciseCatalog.entry(named: key) != nil {
          resolved[exact, default: []].append(exercise)
        } else {
          other[ExerciseNameIndex.key(exercise.name), default: []].append(exercise)
        }
      }
      for (key, exercises) in groups {
        totals[key, default: Accumulator()].add(session, exercises: exercises, offset: offset)
      }
      for (key, exercises) in resolved {
        exactResolved[key, default: []].append(
          Visit(offset: offset, session: session, exercises: exercises))
      }
      for (key, exercises) in other {
        unresolved[key, default: []].append(
          Visit(offset: offset, session: session, exercises: exercises))
      }
    }

    func build() -> LibraryHistoryIndex {
      LibraryHistoryIndex(
        byName: totals.mapValues { $0.finished() }, unresolved: unresolved,
        exactResolved: exactResolved)
    }
  }

  private struct Visit: Sendable {
    let offset: Int
    let session: ExerciseHistoryLookup.IndexedSession
    let exercises: [ExerciseRecord]
  }

  private struct Accumulator {
    var result = IndexedLibraryHistory()
    private var best: SetRecord?

    mutating func add(
      _ session: ExerciseHistoryLookup.IndexedSession, exercises: [ExerciseRecord], offset: Int
    ) {
      result.facts.sessionCount += 1
      best = LibraryHistory.preferred(best, LibraryHistory.best(in: exercises))
      guard result.recent.count < LibrarySessionHistory.limit else { return }
      result.recent.append(
        LibrarySessionEntry(session: session, offset: offset, sets: exercises.flatMap(\.sets)))
    }

    func finished() -> IndexedLibraryHistory {
      var result = result
      result.facts.bestSet = best.flatMap(LibraryHistory.display)
      return result
    }
  }
}
