import Foundation

/// Turns a typed exercise name into the spelling the vault or catalog already uses.
enum ExerciseNameResolver {
  static func resolve(
    _ typed: String, vaultNames: [String], catalog: [CatalogExercise] = ExerciseCatalog.bundled
  ) -> String {
    let wanted = key(typed)
    guard !wanted.isEmpty else { return "" }
    if let used = vaultNames.first(where: { key($0) == wanted }) { return used }
    let index = ExerciseNameIndex(catalog)
    if let listed = index.entry(named: typed) {
      return vaultNames.first { index.entry(named: $0)?.name == listed.name } ?? listed.name
    }
    return wanted.split(separator: " ").map { $0.prefix(1).uppercased() + $0.dropFirst() }
      .joined(separator: " ")
  }

  /// Keeps the spelling rules for names the catalog has never seen.
  static func key(_ name: String) -> String {
    let spaced = name.lowercased()
      .replacingOccurrences(of: "’", with: "'")
      .replacingOccurrences(of: "'s", with: " ")
      .replacingOccurrences(of: "-", with: " ")
    return spaced.split(whereSeparator: { $0.isWhitespace || $0 == "'" })
      .map { ExerciseNameIndex.singular(String($0)) }
      .joined(separator: " ")
  }
}

struct ExerciseNameIndex {
  private let canonical: [String: CatalogExercise]
  private let normalizedNames: [String: CatalogExercise]
  private let aliasEntries: [String: CatalogExercise]

  init(_ exercises: [CatalogExercise]) {
    canonical = Self.index(exercises.map { (ExerciseCatalog.key($0.name), $0) })
    normalizedNames = Self.index(exercises.map { (Self.key($0.name), $0) })
    let aliases = exercises.flatMap { exercise in
      Self.aliases(for: exercise).map { (Self.key($0), exercise) }
    }
    aliasEntries = Self.index(aliases)
  }

  func entry(named name: String, fallback: Self? = nil) -> CatalogExercise? {
    let exact = ExerciseCatalog.key(name)
    if let exercise = canonical[exact] ?? fallback?.canonical[exact] { return exercise }
    let normalized = Self.key(name)
    return normalizedNames[normalized] ?? fallback?.normalizedNames[normalized]
      ?? aliasEntries[normalized] ?? fallback?.aliasEntries[normalized]
  }

  static func aliases(for exercise: CatalogExercise) -> [String] {
    exercise.aliases + (legacyAliases[ExerciseCatalog.key(exercise.name)] ?? [])
  }

  private static func index(_ entries: [(String, CatalogExercise)]) -> [String: CatalogExercise] {
    Dictionary(entries.filter { !$0.0.isEmpty }, uniquingKeysWith: { first, _ in first })
  }

  private static let legacyAliases: [String: [String]] = [
    "bench press": ["bp", "bench"],
    "overhead press": ["ohp"],
    "romanian deadlift": ["rdl", "sldl", "stiff leg deadlift", "stiff legged deadlift"],
    "deadlift": ["dl"],
    "close-grip bench press": ["cgbp"],
    "front squat": ["fs"],
    "bulgarian split squat": ["bss"],
    "pull-up": ["pu"],
  ]

  static func key(_ name: String) -> String {
    let spaced = name.folding(options: [.caseInsensitive, .widthInsensitive], locale: nil)
      .replacingOccurrences(of: "’", with: "'")
      .replacingOccurrences(of: "'s", with: " ")
    return spaced.split { !$0.isLetter && !$0.isNumber }
      .map { singular(String($0)) }
      .joined(separator: " ")
  }

  static func singular(_ word: String) -> String {
    guard word.count >= 3 else { return word }
    if word.hasSuffix("ies") { return String(word.dropLast(3)) + "y" }
    for ending in ["ches", "shes", "xes", "sses"] where word.hasSuffix(ending) {
      return String(word.dropLast(2))
    }
    if word.hasSuffix("s"), !word.hasSuffix("ss") { return String(word.dropLast()) }
    return word
  }
}

/// What the Add exercise sheet offers for a typed name. Search ranks by its own rules, so a
/// resolved catalog name is offered whenever the result list does not show it.
enum TypedExercise: Equatable {
  case use(String)
  case create(String)

  static func offer(
    for typed: String, vaultNames: [String], catalog: [CatalogExercise], listed: [CatalogExercise]
  ) -> TypedExercise? {
    let name = ExerciseNameResolver.resolve(typed, vaultNames: vaultNames, catalog: catalog)
    guard !name.isEmpty, !listed.contains(where: { $0.name == name }) else { return nil }
    let known = vaultNames.contains(name) || catalog.contains { $0.name == name }
    if known { return .use(name) }
    // Translations are suggestions only. A user must pick the intended catalog row,
    // particularly when a localized alias matches more than one movement.
    let query = ExerciseNameIndex.key(typed)
    for row in listed {
      guard let labels = row.labels else { continue }
      if labels.name.map(ExerciseNameIndex.key) == query
        || labels.aliases.contains(where: { ExerciseNameIndex.key($0) == query })
      {
        return nil
      }
    }
    return .create(name)
  }
}
