import Foundation

/// The exercises closest to one being replaced, by shared primary muscles, then type,
/// equipment, and secondary muscles.
enum SimilarCatalog {
  struct Groups: Equatable {
    var similar: [CatalogExercise]
    var rest: [CatalogExercise]
  }

  static let limit = 8

  /// Similar is a browsing aid; while a query is typed the ranked results stand alone.
  static func shown(
    replacing name: String?, query: String, listed: [CatalogExercise], catalog: [CatalogExercise]
  ) -> Groups? {
    guard let name, query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
      return nil
    }
    return groups(replacing: name, listed: listed, catalog: catalog)
  }

  static func groups(
    replacing name: String, listed: [CatalogExercise], catalog: [CatalogExercise]
  ) -> Groups {
    guard let source = catalog.first(where: { sameName($0.name, name) }) else {
      return Groups(similar: [], rest: listed)
    }
    var ranked: [Ranked] = []
    for (offset, exercise) in listed.enumerated() where !sameName(exercise.name, source.name) {
      let points = score(exercise, against: source)
      if points > 0 { ranked.append(Ranked(exercise: exercise, score: points, offset: offset)) }
    }
    ranked.sort { $0.score == $1.score ? $0.offset < $1.offset : $0.score > $1.score }
    let similar = ranked.prefix(limit).map(\.exercise)
    let picked = Set(similar.map { normalize($0.name) })
    return Groups(similar: similar, rest: listed.filter { !picked.contains(normalize($0.name)) })
  }

  private struct Ranked {
    var exercise: CatalogExercise
    var score: Int
    var offset: Int
  }

  /// Each tier outweighs everything below it, so one shared primary muscle beats a
  /// matching type, equipment, and secondary muscles together.
  private static func score(_ exercise: CatalogExercise, against source: CatalogExercise) -> Int {
    let primary = overlap(exercise.primaryMuscles, source.primaryMuscles)
    let type = exercise.type == source.type ? 1 : 0
    let equipment = sameName(exercise.equipment, source.equipment) ? 1 : 0
    let secondary =
      overlap(exercise.secondaryMuscles, source.secondaryMuscles)
      + overlap(exercise.primaryMuscles, source.secondaryMuscles)
    return primary * 1000 + type * 100 + equipment * 10 + min(secondary, 9)
  }

  private static func overlap(_ left: [String], _ right: [String]) -> Int {
    Set(left.map(normalize)).intersection(right.map(normalize)).count
  }

  private static func sameName(_ left: String, _ right: String) -> Bool {
    normalize(left) == normalize(right)
  }

  private static func normalize(_ text: String) -> String {
    text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
  }
}
