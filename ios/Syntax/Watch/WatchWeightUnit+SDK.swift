import Foundation

extension WatchWeightUnit {
  var mass: MassUnitSpec? {
    switch self {
    case .kg: .kg
    case .lbs: .lbs
    case .bw: nil
    }
  }

  init(_ unit: MassUnitSpec) {
    self = unit == .lbs ? .lbs : .kg
  }
}
