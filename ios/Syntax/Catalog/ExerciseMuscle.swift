import Foundation

enum ExerciseMuscle: String, CaseIterable {
  case chest, lats, traps, neck, biceps, triceps, forearms
  case quads, hamstrings, glutes, calves, adductors, abductors, core, obliques
  case upperBack = "upper-back"
  case lowerBack = "lower-back"
  case frontDelts = "front-delts"
  case sideDelts = "side-delts"
  case rearDelts = "rear-delts"
  case hipFlexors = "hip-flexors"

  var group: MuscleGroup {
    switch self {
    case .chest: .chest
    case .lats, .traps, .upperBack, .lowerBack, .neck: .back
    case .frontDelts, .sideDelts, .rearDelts: .shoulders
    case .biceps, .triceps, .forearms: .arms
    case .quads, .hamstrings, .glutes, .calves, .adductors, .abductors, .hipFlexors: .legs
    case .core, .obliques: .core
    }
  }

  static func matching(_ text: String) -> [Self] {
    let key = text.lowercased().split { $0.isWhitespace || $0 == "_" || $0 == "-" }
      .joined(separator: "-")
    if let muscle = Self(rawValue: key) { return [muscle] }
    switch key {
    case "back": return [.lats, .upperBack, .lowerBack, .traps]
    case "shoulders": return [.frontDelts, .sideDelts, .rearDelts]
    case "arms": return [.biceps, .triceps, .forearms]
    case "legs":
      return [.quads, .hamstrings, .glutes, .calves, .adductors, .abductors, .hipFlexors]
    default: return []
    }
  }
}
