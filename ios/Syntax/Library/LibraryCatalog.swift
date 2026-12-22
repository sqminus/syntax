import Foundation

struct LibraryRow: Equatable, Identifiable, Sendable {
  var exercise: CatalogExercise
  var isCustom: Bool

  var id: String { isCustom ? "custom:\(exercise.id)" : exercise.name }
}

struct LibrarySection: Equatable, Identifiable, Sendable {
  var muscle: String
  var rows: [LibraryRow]

  var id: String { muscle }

  var localizedTitle: String {
    guard let token = rows.first?.exercise.primaryMuscles.first else { return muscle }
    return ExerciseCatalog.terms["muscle." + token] ?? muscle
  }
}

struct LibraryBestSet: Equatable, Sendable {
  var line: String
}

struct LibraryHistoryFacts: Equatable, Sendable {
  var sessionCount: Int
  var bestSet: LibraryBestSet?
}

enum LibraryFilter: Equatable, Hashable, Sendable {
  case all
  case logged
  case custom
  case muscle(MuscleGroup)

  static let options: [Self] = [.all, .logged, .custom] + MuscleGroup.allCases.map(Self.muscle)

  var localizedTitle: String {
    switch self {
    case .all: String(localized: "All")
    case .logged: String(localized: "Logged")
    case .custom: String(localized: "Custom")
    case .muscle(let group): group.localizedTitle
    }
  }

  var title: String {
    switch self {
    case .all: "All"
    case .logged: "Logged"
    case .custom: "Custom"
    case .muscle(let group): group.rawValue.capitalized
    }
  }
}

enum LibraryCatalog {
  struct Query: Equatable, Sendable {
    let custom: [CatalogExercise]
    let text: String
    let filter: LibraryFilter
    let loggedNames: Set<String>
  }

  private static let bundledKeys = Set(ExerciseCatalog.bundled.map { ExerciseCatalog.key($0.name) })

  @concurrent static func sections(for query: Query) async -> [LibrarySection] {
    guard !Task.isCancelled else { return [] }
    return sections(
      custom: query.custom, query: query.text, filter: query.filter, loggedNames: query.loggedNames)
  }

  static func sections(
    bundled: [CatalogExercise]? = nil, custom: [CatalogExercise], query: String,
    filter: LibraryFilter = .all, loggedNames: Set<String> = []
  ) -> [LibrarySection] {
    let keys = bundled.map { Set($0.map { ExerciseCatalog.key($0.name) }) } ?? bundledKeys
    var customKeys = Set<String>()
    let additions = custom.filter {
      let key = ExerciseCatalog.key($0.name)
      return !keys.contains(key) && customKeys.insert(key).inserted
    }
    let base = bundled ?? ExerciseCatalog.bundled
    let merged = additions.isEmpty ? base : base + additions
    let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
    let needsIndex = filter == .logged || (filter == .all && !trimmed.isEmpty)
    let names =
      needsIndex ? bundled.map(ExerciseNameIndex.init) ?? ExerciseCatalog.bundledNames : nil
    let additionalNames = names != nil && !additions.isEmpty ? ExerciseNameIndex(additions) : nil
    let pool = filtered(
      merged, filter: filter, customKeys: customKeys, loggedNames: loggedNames,
      names: names, additionalNames: additionalNames)
    let results = CatalogSearch.results(
      in: pool, query: query, names: filter == .all ? names : nil,
      additionalNames: filter == .all ? additionalNames : nil)
    let matches = results.map { exercise in
      LibraryRow(
        exercise: exercise, isCustom: customKeys.contains(ExerciseCatalog.key(exercise.name)))
    }
    guard !matches.isEmpty else { return [] }
    if !trimmed.isEmpty {
      return [LibrarySection(muscle: "", rows: matches)]
    }
    return grouped(matches)
  }

  private static func filtered(
    _ exercises: [CatalogExercise], filter: LibraryFilter, customKeys: Set<String>,
    loggedNames: Set<String>, names: ExerciseNameIndex?, additionalNames: ExerciseNameIndex?
  ) -> [CatalogExercise] {
    switch filter {
    case .all:
      return exercises
    case .custom:
      return exercises.filter { customKeys.contains(ExerciseCatalog.key($0.name)) }
    case .muscle(let group):
      return exercises.filter { $0.muscleGroup == group }
    case .logged:
      let logged = Set(
        loggedNames.compactMap { names?.entry(named: $0, fallback: additionalNames)?.name })
      return exercises.filter { logged.contains($0.name) }
    }
  }

  private static func grouped(_ matches: [LibraryRow]) -> [LibrarySection] {
    var titles: [String] = []
    var rowsByTitle: [String: [LibraryRow]] = [:]
    for row in matches {
      let title = muscleTitle(row.exercise)
      if rowsByTitle[title] == nil { titles.append(title) }
      rowsByTitle[title, default: []].append(row)
    }
    return titles.compactMap { title in
      rowsByTitle[title].map { LibrarySection(muscle: title, rows: $0) }
    }
  }

  private static func muscleTitle(_ exercise: CatalogExercise) -> String {
    let trimmed =
      exercise.primaryMuscles.first?
      .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    let token = trimmed.isEmpty ? exercise.muscleGroup.rawValue : trimmed
    return CustomExerciseTaxonomy.label(token)
  }
}

enum LibraryHistory {
  static func facts(
    named name: String, in workouts: [[ExerciseRecord]], exercise: CatalogExercise? = nil
  ) -> LibraryHistoryFacts {
    let matches = nameMatcher(name, exercise: exercise)
    let present = workouts.map { workout in
      workout.filter { matches($0.name) && !$0.sets.isEmpty }
    }.filter { !$0.isEmpty }
    let logged = present.flatMap { $0 }
    return LibraryHistoryFacts(
      sessionCount: present.count, bestSet: best(in: logged).flatMap(display))
  }

  static func nameMatcher(
    _ name: String, exercise: CatalogExercise?
  ) -> (String) -> Bool {
    let key = libraryNameKey(name)
    let target = exercise ?? ExerciseCatalog.entry(named: name)
    let custom = target.map { ExerciseNameIndex([$0]) }
    return { candidate in
      guard !key.isEmpty else { return false }
      if libraryNameKey(candidate) == key { return true }
      guard let target else { return false }
      return ExerciseCatalog.bundledNames.entry(named: candidate, fallback: custom)?.name
        == target.name
    }
  }

  static func best(in exercises: [ExerciseRecord]) -> SetRecord? {
    var winner: SetRecord?
    for exercise in exercises {
      winner = preferred(winner, bestWorkingSet(in: exercise.sets))
    }
    return winner
  }

  private static func bestWorkingSet(in sets: [SetRecord]) -> SetRecord? {
    sets.filter(isWorkingLoad).max(by: ranksLower)
  }

  static func preferred(_ current: SetRecord?, _ candidate: SetRecord?) -> SetRecord? {
    guard let candidate else { return current }
    guard let current else { return candidate }
    return ranksLower(current, candidate) ? candidate : current
  }

  private static func ranksLower(_ lhs: SetRecord, _ rhs: SetRecord) -> Bool {
    guard let left = rank(lhs), let right = rank(rhs) else { return false }
    return left < right
  }

  private static func rank(_ set: SetRecord) -> (Double, UInt32)? {
    guard case .load(let weight, let unit, _, let reps) = set.body, let weight else { return nil }
    return (WorkoutWorkingLoad.kilograms(weight, unit: unit), reps)
  }

  private static func isWorkingLoad(_ set: SetRecord) -> Bool {
    guard !set.warmup, case .load(let weight, _, _, _) = set.body else { return false }
    return weight != nil
  }

  static func display(_ set: SetRecord) -> LibraryBestSet? {
    let text = set.raw.trimmingCharacters(in: .whitespacesAndNewlines)
    if !text.isEmpty { return LibraryBestSet(line: text) }
    guard let line = formatted(set) else { return nil }
    return LibraryBestSet(line: line)
  }

  private static func formatted(_ set: SetRecord) -> String? {
    guard case .load(let weight, let unit, _, let reps) = set.body, let weight else { return nil }
    let amount = WeightText.format(weight)
    switch unit {
    case .kg:
      return "\(amount)kg × \(reps)"
    case .lbs:
      return "\(amount)lbs × \(reps)"
    case .bodyweight:
      return "BW × \(reps)"
    }
  }
}

private func libraryNameKey(_ name: String) -> String {
  name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
}
