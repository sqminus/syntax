import Foundation

enum CustomExerciseKind: String, CaseIterable, Equatable {
  case compound
  case isolation
  case cardio
  case timed
}

struct CustomExerciseDraft: Equatable {
  var name: String
  var type: CustomExerciseKind
  var primaryMuscles: [String]
  var secondaryMuscles: [String]
  var equipment: [String]
}

enum CustomExerciseTaxonomy {
  struct Region: Equatable {
    var title: String
    var muscles: [String]
  }

  static let regions: [Region] = [
    Region(
      title: "Upper",
      muscles: [
        "chest", "back", "shoulders", "front-delts", "side-delts", "rear-delts", "traps", "lats",
      ]),
    Region(title: "Arms", muscles: ["biceps", "triceps", "forearms"]),
    Region(title: "Lower", muscles: ["legs", "quads", "hamstrings", "glutes", "calves"]),
    Region(title: "Core", muscles: ["core"]),
  ]

  static let equipment = [
    "barbell", "dumbbell", "cable", "machine", "bodyweight", "kettlebell", "band", "bench",
    "squat-rack", "pull-up-bar", "dip-bars", "ez-bar", "smith-machine", "trap-bar",
  ]

  static func label(_ token: String) -> String {
    token.replacingOccurrences(of: "-", with: " ").capitalized
  }

  static func muscleGroup(for muscles: [String]) -> MuscleGroup? {
    muscles.lazy.compactMap { ExerciseMuscle.matching($0).first?.group }.first
  }
}

enum CustomExerciseStore {
  static let path = "exercises.json"

  static func catalogEntries(in data: Data) -> [CatalogExercise] {
    guard let array = try? JSONSerialization.jsonObject(with: data) as? [Any] else { return [] }
    return array.compactMap { item in
      guard let row = item as? [String: Any] else { return nil }
      return catalogEntry(from: row)
    }
  }

  static func adding(_ draft: CustomExerciseDraft, to data: Data?) throws -> Data {
    let id = identifier(for: draft.name)
    guard !id.isEmpty, !draft.primaryMuscles.isEmpty else { throw CustomExerciseReject.invalid }
    var rows = try rows(from: data)
    let incoming = object(for: draft, id: id)
    let nameKey = ExerciseCatalog.key(draft.name)
    if let index = rows.firstIndex(where: { rowNameKey($0) == nameKey }) {
      rows[index] = merging(object(for: draft, id: rowIdentifier(rows[index])), into: rows[index])
    } else if rows.contains(where: { rowIdentifier($0) == id }) {
      throw CustomExerciseReject.invalid
    } else {
      rows.append(incoming)
    }
    return try JSONSerialization.data(withJSONObject: rows, options: [.prettyPrinted, .sortedKeys])
  }

  static func removing(name: String, from data: Data) throws -> Data {
    let nameKey = ExerciseCatalog.key(name)
    let rows = try rows(from: data)
    guard !nameKey.isEmpty else { return data }
    let id = identifier(for: name)
    let matchingNames = rows.contains { rowNameKey($0) == nameKey }
    let kept = rows.filter { row in
      if matchingNames { return rowNameKey(row) != nameKey }
      return id.isEmpty || rowIdentifier(row) != id
    }
    guard kept.count != rows.count else { return data }
    return try JSONSerialization.data(withJSONObject: kept, options: [.prettyPrinted, .sortedKeys])
  }

  // Match the old file's id: lowercase, then collapse each run that is not an
  // ASCII letter or digit into one hyphen.
  static func identifier(for name: String) -> String {
    var output = ""
    var dash = false
    for character in name.lowercased() {
      let alphanumeric = character.isASCII && (character.isLetter || character.isNumber)
      if alphanumeric {
        output.append(character)
        dash = false
      } else if !output.isEmpty, !dash {
        output.append("-")
        dash = true
      }
    }
    if output.hasSuffix("-") { output.removeLast() }
    return output
  }

  private static func rowNameKey(_ row: [String: Any]) -> String {
    ExerciseCatalog.key((row["name"] as? String) ?? "")
  }

  private static func rowIdentifier(_ row: [String: Any]) -> String {
    if let id = row["id"] as? String, !id.isEmpty { return id }
    return identifier(for: (row["name"] as? String) ?? "")
  }

  private static func catalogEntry(from row: [String: Any]) -> CatalogExercise? {
    guard let name = trimmedName(row["name"]) else { return nil }
    let primary = strings(row["primaryMuscles"])
    let secondary = strings(row["secondaryMuscles"])
    guard let group = CustomExerciseTaxonomy.muscleGroup(for: primary + secondary)
    else { return nil }
    let type = (row["type"] as? String) ?? CustomExerciseKind.compound.rawValue
    return CatalogExercise(
      name: name,
      type: exerciseKind(type),
      primaryMuscles: primary,
      secondaryMuscles: secondary,
      equipment: equipmentLabel(row["equipment"]),
      muscleGroup: group,
      catalogID: trimmedName(row["id"]),
      aliases: strings(row["aliases"]),
      trackingMode: trimmedName(row["trackingMode"]),
      instructions: strings(row["instructions"]),
      tags: strings(row["tags"]),
      baseExercise: trimmedName(row["baseExercise"])
    )
  }

  private static func trimmedName(_ value: Any?) -> String? {
    guard let name = value as? String else { return nil }
    let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
    return trimmed.isEmpty ? nil : trimmed
  }

  private static func exerciseKind(_ raw: String) -> ExerciseKind {
    if raw.lowercased() == CustomExerciseKind.cardio.rawValue { return .cardio }
    if raw.lowercased() == CustomExerciseKind.timed.rawValue { return .timed }
    return .strength
  }

  private static func equipmentLabel(_ value: Any?) -> String {
    let token = trimmedName(value) ?? strings(value).first ?? ""
    return token.replacingOccurrences(of: "-", with: " ")
  }

  private static func strings(_ value: Any?) -> [String] {
    guard let values = value as? [Any] else { return [] }
    return values.compactMap { $0 as? String }
  }

  private static func object(for draft: CustomExerciseDraft, id: String) -> [String: Any] {
    [
      "custom": true,
      "equipment": draft.equipment,
      "id": id,
      "name": draft.name,
      "primaryMuscles": draft.primaryMuscles,
      "secondaryMuscles": draft.secondaryMuscles,
      "type": draft.type.rawValue,
    ]
  }

  private static func merging(
    _ incoming: [String: Any], into existing: [String: Any]
  ) -> [String: Any] {
    var merged = existing
    for (key, value) in incoming { merged[key] = value }
    return merged
  }

  private static func rows(from data: Data?) throws -> [[String: Any]] {
    guard let data, !data.isEmpty else { return [] }
    let parsed = try JSONSerialization.jsonObject(with: data)
    guard let array = parsed as? [Any] else { throw CustomExerciseReject.invalid }
    return try array.map { item in
      guard let row = item as? [String: Any] else { throw CustomExerciseReject.invalid }
      return row
    }
  }
}

extension CustomExerciseStore {
  static func load(from vault: VaultStore?) async -> [CatalogExercise] {
    guard let vault else { return [] }
    guard case .data(let data, _) = await vault.read(relativePath: path) else { return [] }
    return catalogEntries(in: data)
  }

  static func save(_ draft: CustomExerciseDraft, to vault: VaultStore) async -> Bool {
    await update(vault, createsMissingFile: true) { try adding(draft, to: $0) }
  }

  /// True once `exercises.json` no longer lists `name`, including when the file is absent.
  static func delete(name: String, in vault: VaultStore) async -> Bool {
    await update(vault, createsMissingFile: false) { data in
      guard let data else { throw CustomExerciseReject.invalid }
      return try removing(name: name, from: data)
    }
  }

  private static func update(
    _ vault: VaultStore, createsMissingFile: Bool, transform: (Data?) throws -> Data
  ) async -> Bool {
    for _ in 0..<2 {
      let step = await writeOnce(
        vault, createsMissingFile: createsMissingFile, transform: transform)
      switch step {
      case .saved:
        return true
      case .failed:
        return false
      case .retry:
        continue
      }
    }
    return false
  }

  private static func writeOnce(
    _ vault: VaultStore, createsMissingFile: Bool, transform: (Data?) throws -> Data
  ) async -> CustomExerciseWriteStep {
    switch await vault.read(relativePath: path) {
    case .data(let data, let sha):
      guard let updated = try? transform(data) else { return .failed }
      if updated == data { return .saved }
      let result = await vault.commit(
        relativePath: path, contents: updated, expectedSHA256: sha)
      return finish(result)
    case .missingFolder:
      // ENOENT for an absent file is reported as a missing folder.
      guard createsMissingFile else { return .saved }
      guard let created = try? transform(nil) else { return .failed }
      return finish(await vault.create(relativePath: path, contents: created))
    default:
      return .failed
    }
  }

  private static func finish(_ result: VaultCommitResult) -> CustomExerciseWriteStep {
    switch result {
    case .confirmed:
      return .saved
    case .conflict:
      return .retry
    default:
      return .failed
    }
  }
}

private enum CustomExerciseReject: Error { case invalid }

private enum CustomExerciseWriteStep { case saved, failed, retry }

struct CustomExerciseEdit {
  let exercise: CatalogExercise
  let draft: CustomExerciseDraft
  let digest: String
  let root: URL
}

extension CustomExerciseStore {
  static func loadEdit(for exercise: CatalogExercise, from vault: VaultStore) async
    -> CustomExerciseEdit?
  {
    guard let root = await vault.openRoot(),
      case .data(let data, let digest) = await vault.read(relativePath: path, root: root),
      let row = try? rows(from: data).first(where: { matches($0, exercise: exercise) }),
      let current = catalogEntry(from: row)
    else { return nil }
    let rawType = (row["type"] as? String)?.lowercased() ?? ""
    let equipment = (row["equipment"] as? String).map { [$0] } ?? strings(row["equipment"])
    let draft = CustomExerciseDraft(
      name: current.name, type: CustomExerciseKind(rawValue: rawType) ?? .compound,
      primaryMuscles: current.primaryMuscles, secondaryMuscles: current.secondaryMuscles,
      equipment: equipment)
    return CustomExerciseEdit(exercise: current, draft: draft, digest: digest, root: root)
  }

  static func save(
    _ draft: CustomExerciseDraft, over edit: CustomExerciseEdit, to vault: VaultStore
  ) async -> CatalogExercise? {
    guard case .data(let data, let digest) = await vault.read(relativePath: path, root: edit.root),
      digest == edit.digest, let result = try? editing(draft, exercise: edit.exercise, in: data)
    else { return nil }
    let write = await vault.commit(
      relativePath: path, contents: result.data, expectedSHA256: digest, root: edit.root)
    guard case .confirmed = write else { return nil }
    return result.exercise
  }

  static func editing(
    _ draft: CustomExerciseDraft, exercise: CatalogExercise, in data: Data
  ) throws -> (data: Data, exercise: CatalogExercise) {
    var rows = try rows(from: data)
    guard let index = rows.firstIndex(where: { matches($0, exercise: exercise) }) else {
      throw CustomExerciseReject.invalid
    }
    let nameKey = ExerciseCatalog.key(draft.name)
    guard !nameKey.isEmpty, ExerciseCatalog.bundledNames.entry(named: draft.name) == nil,
      !rows.enumerated().contains(where: { offset, row in
        offset != index && rowNameKey(row) == nameKey
      })
    else { throw CustomExerciseReject.invalid }
    var incoming = object(for: draft, id: rowIdentifier(rows[index]))
    if exercise.catalogID == nil { incoming["id"] = nil }
    if nameKey != ExerciseCatalog.key(exercise.name) {
      let aliases = strings(rows[index]["aliases"])
      incoming["aliases"] = aliases.contains(exercise.name) ? aliases : aliases + [exercise.name]
    }
    rows[index] = merging(incoming, into: rows[index])
    guard let updated = catalogEntry(from: rows[index]) else { throw CustomExerciseReject.invalid }
    let data = try JSONSerialization.data(
      withJSONObject: rows, options: [.prettyPrinted, .sortedKeys])
    return (data, updated)
  }

  private static func matches(_ row: [String: Any], exercise: CatalogExercise) -> Bool {
    if let id = exercise.catalogID, id != row["id"] as? String { return false }
    return rowNameKey(row) == ExerciseCatalog.key(exercise.name)
  }
}
