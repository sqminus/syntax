import Foundation

struct RememberedDefaultsStore: Equatable {
  var defaults: UserDefaults?

  static let live: RememberedDefaultsStore = {
    #if DEBUG && targetEnvironment(simulator)
      // A user's previous exercise defaults must not prefill a synthetic test vault.
      if SnapshotLaunch.simulatorRunRoot != nil { return RememberedDefaultsStore(defaults: nil) }
    #endif
    return RememberedDefaultsStore(defaults: .standard)
  }()

  static func == (lhs: RememberedDefaultsStore, rhs: RememberedDefaultsStore) -> Bool {
    lhs.defaults === rhs.defaults
  }

  func value(for exerciseName: String) -> ExerciseDefaults? {
    guard let data = defaults?.data(forKey: Self.key(exerciseName)) else { return nil }
    guard let stored = try? JSONDecoder().decode(StoredExerciseDefaults.self, from: data) else {
      return nil
    }
    let bodyweight = stored.bodyweight ?? false
    let unit: MassUnitSpec = stored.unit == "lbs" ? .lbs : .kg
    return ExerciseDefaults(
      weight: stored.weight, reps: stored.reps, unit: unit, bodyweight: bodyweight)
  }

  func save(_ value: ExerciseDefaults, for exerciseName: String) {
    guard let defaults else { return }
    let stored = StoredExerciseDefaults(
      weight: value.weight,
      reps: value.reps,
      unit: value.bodyweight ? nil : (value.unit == .lbs ? "lbs" : "kg"),
      bodyweight: value.bodyweight ? true : nil
    )
    guard let data = try? JSONEncoder().encode(stored) else { return }
    defaults.set(data, forKey: Self.key(exerciseName))
  }

  func clearAll() {
    guard let defaults else { return }
    for key in defaults.dictionaryRepresentation().keys where key.hasPrefix(Self.prefix) {
      defaults.removeObject(forKey: key)
    }
  }

  private static let prefix = "syntax.remembered-defaults."

  private static func key(_ exerciseName: String) -> String {
    prefix + exerciseName.lowercased()
  }
}

private struct StoredExerciseDefaults: Codable {
  var weight: Double?
  var reps: UInt32?
  var unit: String?
  var bodyweight: Bool?
}
