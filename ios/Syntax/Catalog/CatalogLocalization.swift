import CryptoKit
import Foundation

/// Display and lookup metadata only. Never encoded into the catalog or sent to the vault.
struct CatalogLabels: Equatable, Sendable {
  let name: String?
  let aliases: [String]
  let instructions: [String]?
  let group: String?
  let equipment: String?
  let searchFields: String
}

extension MuscleGroup {
  var localizedTitle: String {
    ExerciseCatalog.terms["group." + rawValue] ?? rawValue.capitalized
  }
}

extension CatalogExercise {
  var localizedName: String { labels?.name ?? name }
  var localizedGroup: String { labels?.group ?? muscleGroup.rawValue.capitalized }
  var localizedEquipment: String { labels?.equipment ?? equipment.capitalized }
  var localizedInstructions: [String] { labels?.instructions ?? instructions }
}

struct CatalogLocalization: Decodable {
  private struct Manifest: Decodable {
    let schema: Int
    let locale: String
    let catalogSha256: String
    let packSha256: String
  }

  private struct Entry: Decodable {
    let name: String
    let aliases: [String]?
    let instructions: [String]?
  }

  private let schema: Int
  private let locale: String
  private let exercises: [String: Entry]
  let terms: [String: String]

  static func load(
    bundle: Bundle, language: String?, catalog: Data
  ) -> CatalogLocalization? {
    // Use the actual resource selected by iOS, including per-app language overrides.
    guard language == "zh-Hans",
      let url = bundle.url(forResource: "exercise-l10n-zh-Hans", withExtension: "json"),
      let metadata = bundle.url(
        forResource: "exercise-l10n-zh-Hans.manifest", withExtension: "json"),
      let pack = try? Data(contentsOf: url), let manifest = try? Data(contentsOf: metadata)
    else { return nil }
    return validated(catalog: catalog, pack: pack, manifest: manifest)
  }

  static func validated(catalog: Data, pack: Data, manifest: Data) -> CatalogLocalization? {
    let decoder = JSONDecoder()
    guard let info = try? decoder.decode(Manifest.self, from: manifest),
      info.schema == 1, info.locale == "zh-Hans",
      digest(catalog) == info.catalogSha256, digest(pack) == info.packSha256,
      let result = try? decoder.decode(Self.self, from: pack),
      result.schema == info.schema, result.locale == info.locale
    else { return nil }
    return result
  }

  private static func digest(_ data: Data) -> String {
    SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
  }

  /// Apply only while loading the bundled catalog. User exercises may reuse a catalog ID.
  func localizeBuiltins(_ catalog: [CatalogExercise]) -> [CatalogExercise] {
    catalog.map { exercise in
      guard let id = exercise.catalogID else { return exercise }
      var row = exercise
      let entry = exercises[id]
      let group = terms["group." + row.muscleGroup.rawValue]
      let equipment = terms["equipment." + row.equipment]
      let muscles = (row.primaryMuscles + row.secondaryMuscles).compactMap { terms["muscle." + $0] }
      var fields = [row.name, row.equipment, row.muscleGroup.rawValue]
      fields += ExerciseNameIndex.aliases(for: row)
      fields += row.primaryMuscles + row.secondaryMuscles
      fields += [group, equipment, entry?.name].compactMap { $0 }
      fields += muscles + (entry?.aliases ?? [])
      row.labels = CatalogLabels(
        name: entry?.name, aliases: entry?.aliases ?? [],
        instructions: entry?.instructions?.count == row.instructions.count
          ? entry?.instructions : nil,
        group: group, equipment: equipment,
        searchFields: fields.joined(separator: " ").lowercased())
      return row
    }
  }
}
