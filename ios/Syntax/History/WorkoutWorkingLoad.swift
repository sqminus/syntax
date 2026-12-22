import Foundation

enum WorkoutWorkingLoad {
  private static let kilogramsPerPound = 0.453_592_37

  static func kilograms(_ weight: Double, unit: SetUnitView) -> Double {
    unit == .lbs ? weight * kilogramsPerPound : weight
  }

  static func display(_ kilograms: Double, unit: WeightUnit) -> Double {
    unit == .pounds ? kilograms / kilogramsPerPound : kilograms
  }

  static func volume(_ set: SetRecord) -> Double {
    guard !set.warmup, case .load(let weight, let unit, _, let reps) = set.body,
      unit != .bodyweight, let weight, weight.isFinite, weight > 0
    else { return 0 }
    return kilograms(weight, unit: unit) * Double(reps)
  }

  static func beats(weight: Double, reps: UInt32, priorWeight: Double, priorReps: UInt32) -> Bool {
    let difference = weight - priorWeight
    return difference > 0.000_001 || (abs(difference) <= 0.000_001 && reps > priorReps)
  }
}
