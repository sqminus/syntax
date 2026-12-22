import Foundation

/// Distance unit for cardio and loaded-carry sets.
enum DistanceUnit: String, Codable, CaseIterable, Equatable, Sendable {
  case m
  case km
  case mi

  var headerLabel: String {
    "DIST (\(rawValue))"
  }

  func toggled(imperial: Bool = WeightUnit.preferred() == .pounds) -> DistanceUnit {
    switch self {
    case .m: imperial ? .mi : .km
    case .km, .mi: .m
    }
  }

  func display(_ amount: Double, in unit: DistanceUnit) -> String {
    guard self != unit else { return SetEntryDraft.display(amount) }
    let value = Measurement(value: amount, unit: length).converted(to: unit.length).value
    return value.formatted(
      .number.grouping(.never).precision(.significantDigits(1...8))
        .locale(Locale(identifier: "en_US_POSIX")))
  }

  private var length: UnitLength {
    switch self {
    case .m: .meters
    case .km: .kilometers
    case .mi: .miles
    }
  }

  static func parsed(from text: String) -> DistanceUnit? {
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    guard !trimmed.isEmpty else { return nil }
    let suffix = String(trimmed.drop(while: { $0.isNumber || $0 == "." || $0 == " " }))
    switch suffix {
    case "km": return .km
    case "mi", "mile", "miles": return .mi
    case "m", "meter", "meters": return .m
    default: return nil
    }
  }

  static func strippingUnit(from text: String) -> String {
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard parsed(from: trimmed) != nil else { return trimmed }
    let number = trimmed.prefix(while: { $0.isNumber || $0 == "." })
    return String(number)
  }

  static func defaultUnit(
    for exerciseName: String,
    imperial: Bool = WeightUnit.preferred() == .pounds
  ) -> DistanceUnit {
    if ExerciseDistanceConfig.usesMeters(named: exerciseName) {
      return .m
    }
    return imperial ? .mi : .km
  }
}

/// User-selectable logging layout for an exercise card.
enum ExerciseLoggingMode: String, Codable, CaseIterable, Equatable, Sendable {
  case loadReps
  case distTime
  case loadDist
  case timed

  var label: String {
    switch self {
    case .loadReps: "Load × Reps"
    case .distTime: "Distance × Time"
    case .loadDist: "Load × Distance"
    case .timed: "Timed"
    }
  }

  var symbol: String {
    switch self {
    case .loadReps: "dumbbell"
    case .distTime: "figure.run"
    case .loadDist: "scalemass"
    case .timed: "timer"
    }
  }
}

/// Per-exercise distance unit and loaded-carry classification.
enum ExerciseDistanceConfig {
  private static let meterKeywords: [String] = [
    "sled push", "sled pull", "sled drag", "prowler",
    "farmers carry", "farmer's walk", "farmer walk",
    "sandbag lunges", "sandbag walking lunge",
    "yoke carry", "yoke walk",
    "rowing", "rowerg", "skierg", "ski erg",
    "burpee broad jump", "burpee long jump",
    "wall ball", "swimming", "swim", "shuttle", "sprint",
  ]

  private static let loadedDistanceKeywords: [String] = [
    "sled push", "sled pull", "sled drag",
    "farmers carry", "farmer's walk", "farmer walk",
    "sandbag lunges", "sandbag walking lunge",
    "yoke carry", "yoke walk",
    "prowler push", "prowler sprint",
  ]

  static func usesMeters(named name: String) -> Bool {
    matchesAny(meterKeywords, name: name)
  }

  static func isLoadedDistance(named name: String) -> Bool {
    matchesAny(loadedDistanceKeywords, name: name)
  }

  private static func matchesAny(_ keywords: [String], name: String) -> Bool {
    let raw = normalize(name)
    if keywords.contains(where: { raw.contains($0) }) { return true }
    if let canonical = ExerciseCatalog.entry(named: name)?.name {
      let resolved = normalize(canonical)
      if keywords.contains(where: { resolved.contains($0) }) { return true }
    }
    return false
  }

  private static func normalize(_ name: String) -> String {
    name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
  }
}
