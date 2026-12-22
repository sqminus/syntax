import Foundation

enum RestDuration {
  static let fallback = 120
  static let minimum = 15
}

struct RestSettingsStore: RestDurationStoring {
  private let defaults: UserDefaults
  static let defaultDurationKey = "rest.duration.default"
  private let key = "rest.duration.byExercise"

  init(defaults: UserDefaults = .standard) {
    self.defaults = defaults
  }

  /// The rest an exercise gets before the person sets its own.
  var defaultDuration: Int {
    let saved = defaults.object(forKey: Self.defaultDurationKey) as? Int
    return max(RestDuration.minimum, saved ?? RestDuration.fallback)
  }

  func setDefaultDuration(_ seconds: Int) {
    defaults.set(max(RestDuration.minimum, seconds), forKey: Self.defaultDurationKey)
  }

  func duration(for exercise: String) -> Int? {
    guard let name = nameKey(exercise) else { return nil }
    guard let seconds = defaults.dictionary(forKey: key)?[name] as? Int else { return nil }
    return max(RestDuration.minimum, seconds)
  }

  func setDuration(_ seconds: Int, for exercise: String) {
    guard let name = nameKey(exercise) else { return }
    var saved = defaults.dictionary(forKey: key) ?? [:]
    saved[name] = max(RestDuration.minimum, seconds)
    defaults.set(saved, forKey: key)
  }

  private func nameKey(_ exercise: String) -> String? {
    let name = exercise.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    return name.isEmpty ? nil : name
  }
}
