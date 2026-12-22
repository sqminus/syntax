import Foundation

enum ExerciseKind: String, Codable, Equatable, Sendable {
  case strength
  case cardio
  case timed
}

enum MuscleGroup: String, Codable, Equatable, CaseIterable, Sendable {
  case chest
  case back
  case shoulders
  case legs
  case arms
  case core
}

struct CatalogExercise: Codable, Equatable, Identifiable, Sendable {
  var name: String
  var type: ExerciseKind
  var primaryMuscles: [String]
  var secondaryMuscles: [String]
  var equipment: String
  var muscleGroup: MuscleGroup
  var illustration: String? = nil

  var catalogID: String? = nil
  var aliases: [String] = []
  var trackingMode: String? = nil
  var instructions: [String] = []
  var tags: [String] = []
  var baseExercise: String? = nil

  var labels: CatalogLabels? = nil

  var id: String {
    guard let catalogID, !catalogID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    else { return name }
    return catalogID
  }

  private enum CodingKeys: String, CodingKey {
    case name
    case type
    case primaryMuscles = "primary"
    case secondaryMuscles = "secondary"
    case equipment
    case muscleGroup = "group"
    case illustration
    case catalogID = "id"
    case aliases
    case trackingMode
    case instructions
    case tags
    case baseExercise
  }
}

extension CatalogExercise {
  init(from decoder: Decoder) throws {
    let row = try decoder.container(keyedBy: CodingKeys.self)
    self.init(
      name: try row.decode(String.self, forKey: .name),
      type: try row.decode(ExerciseKind.self, forKey: .type),
      primaryMuscles: try row.decode([String].self, forKey: .primaryMuscles),
      secondaryMuscles: try row.decode([String].self, forKey: .secondaryMuscles),
      equipment: try row.decode(String.self, forKey: .equipment),
      muscleGroup: try row.decode(MuscleGroup.self, forKey: .muscleGroup),
      illustration: try row.decodeIfPresent(String.self, forKey: .illustration),
      catalogID: try row.decodeIfPresent(String.self, forKey: .catalogID),
      aliases: try row.decodeIfPresent([String].self, forKey: .aliases) ?? [],
      trackingMode: try row.decodeIfPresent(String.self, forKey: .trackingMode),
      instructions: try row.decodeIfPresent([String].self, forKey: .instructions) ?? [],
      tags: try row.decodeIfPresent([String].self, forKey: .tags) ?? [],
      baseExercise: try row.decodeIfPresent(String.self, forKey: .baseExercise))
  }
}

enum ExerciseCatalog {
  private static let resources = loadBundled()
  static let bundled = resources.exercises
  static let terms = resources.terms

  /// Real vaults spell the same exercise in any case and spacing; this is the shared match key.
  static func key(_ name: String) -> String {
    name.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
  }

  static func entry(named name: String) -> CatalogExercise? {
    bundledNames.entry(named: name)
  }

  /// The catalog spelling for display; the Markdown keeps whatever the user wrote.
  static func displayName(for name: String) -> String {
    entry(named: name)?.name ?? name
  }

  /// Keep unknown spellings and user titles verbatim, even if they match a search alias.
  static func localizedTitle(for name: String) -> String {
    guard let row = entry(named: name), row.name == name else { return name }
    return row.localizedName
  }

  /// Index localized suggestions only for a canonical heading. Never resolve user
  /// text through a translated alias, which can describe multiple movements.
  static func historySearchNames(for name: String, using index: ExerciseNameIndex = bundledNames)
    -> [String]
  {
    guard let row = index.entry(named: name), row.name == name else { return [name] }
    return [name] + row.aliases + [row.labels?.name].compactMap { $0 } + (row.labels?.aliases ?? [])
  }

  static let bundledNames = ExerciseNameIndex(bundled)

  static func load(from data: Data) throws -> [CatalogExercise] {
    try JSONDecoder().decode(CatalogFile.self, from: data).exercises
  }

  private static func loadBundled() -> (exercises: [CatalogExercise], terms: [String: String]) {
    let bundle = Bundle(for: CatalogAnchor.self)
    guard
      let url = bundle.url(
        forResource: "exercise-catalog", withExtension: "json"),
      let data = try? Data(contentsOf: url),
      let exercises = try? load(from: data)
    else { return ([], [:]) }
    let labels = CatalogLocalization.load(
      bundle: bundle, language: bundle.preferredLocalizations.first, catalog: data)
    return (labels?.localizeBuiltins(exercises) ?? exercises, labels?.terms ?? [:])
  }
}

private struct CatalogFile: Codable {
  var exercises: [CatalogExercise]
}

/// `Bundle(for:)` only resolves the app target when it is given a type from that target.
private final class CatalogAnchor {}
