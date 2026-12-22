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
  static let bundled: [CatalogExercise] = loadBundled()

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

  static let bundledNames = ExerciseNameIndex(bundled)

  static func load(from data: Data) throws -> [CatalogExercise] {
    try JSONDecoder().decode(CatalogFile.self, from: data).exercises
  }

  private static func loadBundled() -> [CatalogExercise] {
    guard
      let url = Bundle(for: CatalogAnchor.self).url(
        forResource: "exercise-catalog", withExtension: "json"),
      let data = try? Data(contentsOf: url),
      let exercises = try? load(from: data)
    else { return [] }
    return exercises
  }
}

private struct CatalogFile: Codable {
  var exercises: [CatalogExercise]
}

/// `Bundle(for:)` only resolves the app target when it is given a type from that target.
private final class CatalogAnchor {}
