import Foundation

/// How a target barbell weight splits into plates on each side.
struct PlateBreakdown: Equatable {
  enum Fit: Equatable {
    case exact
    /// Target minus the loaded bar, in the same unit; always positive.
    case remainder(Double)
    /// The target is at or under the empty bar, so no plates go on.
    case barOnly
  }

  var target: Double
  var bar: Double
  var unit: WeightUnit
  /// Heaviest first, one entry per plate on a single side.
  var perSide: [Double]
  var fit: Fit

  var loaded: Double { bar + 2 * perSide.reduce(0, +) }
}

enum PlateCalculator {
  static func plates(for unit: WeightUnit) -> [Double] {
    switch unit {
    case .kilograms: [25, 20, 15, 10, 5, 2.5, 1.25]
    case .pounds: [45, 35, 25, 10, 5, 2.5]
    }
  }

  static func bars(for unit: WeightUnit) -> [Double] {
    switch unit {
    case .kilograms: [20, 15, 10, 0]
    case .pounds: [45, 35, 25, 0]
    }
  }

  // Work in hundredths so 1.25 kg plates add up without floating-point drift.
  private static let scale = 100.0
  static let maxTarget = 10_000.0

  /// Greedy heaviest-first fill. Every plate set here is a multiple of its smallest
  /// plate, so greedy always reaches the closest load at or under the target.
  static func solve(
    target: Double, bar: Double, unit: WeightUnit, plates available: [Double]? = nil
  ) -> PlateBreakdown {
    let set = (available ?? plates(for: unit)).filter { $0 > 0 && $0 <= maxTarget }.sorted(by: >)
    guard target <= maxTarget, bar >= 0, target > bar else {
      return PlateBreakdown(target: target, bar: bar, unit: unit, perSide: [], fit: .barOnly)
    }
    var side = Int(((target - bar) / 2 * scale).rounded(.down))
    var perSide: [Double] = []
    for plate in set {
      let step = Int((plate * scale).rounded())
      guard step > 0 else { continue }
      while side >= step {
        perSide.append(plate)
        side -= step
      }
    }
    let loadedHundredths =
      Int((bar * scale).rounded()) + 2
      * perSide.reduce(0) {
        $0 + Int(($1 * scale).rounded())
      }
    let left = (Int((target * scale).rounded()) - loadedHundredths)
    let fit: PlateBreakdown.Fit = left <= 0 ? .exact : .remainder(Double(left) / scale)
    return PlateBreakdown(target: target, bar: bar, unit: unit, perSide: perSide, fit: fit)
  }

  /// Parses what the lifter typed; accepts a comma decimal separator.
  static func parse(_ text: String) -> Double? {
    let cleaned = text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
    guard let value = Double(cleaned), value >= 0, value <= maxTarget else { return nil }
    return value
  }

  static func note(for breakdown: PlateBreakdown) -> String {
    let unit = breakdown.unit.rawValue
    switch breakdown.fit {
    case .exact:
      return "Exact: \(WeightText.format(breakdown.loaded)) \(unit)"
    case .remainder(let left):
      return
        "Loads \(WeightText.format(breakdown.loaded)) \(unit) · \(WeightText.format(left)) \(unit) short"
    case .barOnly:
      return "Empty bar: \(WeightText.format(breakdown.bar)) \(unit)"
    }
  }
}

/// Where the calculator starts: the exercise's last logged weight, else the preferred unit.
enum PlateCalculatorSeed {
  static func isBarbellLoad(_ exercise: ExerciseRecord) -> Bool {
    guard !FocusExerciseKind.isCardio(exercise), !FocusExerciseKind.isTimedOnly(exercise) else {
      return false
    }
    return !exercise.sets.contains { set in
      if case .load(_, .bodyweight, _, _) = set.body { return true }
      return false
    }
  }

  static func make(
    for exercise: ExerciseRecord, preferred: WeightUnit = .preferred()
  ) -> (weight: Double?, unit: WeightUnit) {
    for set in exercise.sets.reversed() where !set.warmup {
      guard case .load(let weight?, let unit, _, _) = set.body, unit != .bodyweight else {
        continue
      }
      return (weight, unit == .lbs ? .pounds : .kilograms)
    }
    return (nil, preferred)
  }
}
