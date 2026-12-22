import SwiftUI

/// Every sheet the live session can show. One `.sheet(item:)` keeps two
/// presentations from racing when one closes as the next opens.
enum SessionSheet: Identifiable {
  case adder
  case plates(SetPlateRequest)
  case arrange
  case superset(anchor: UInt32)
  case card(ExerciseCardSheet)

  var id: String {
    switch self {
    case .adder: "adder"
    case .plates(let request): "plates-\(request.id)"
    case .arrange: "arrange"
    case .superset(let anchor): "superset-\(anchor)"
    case .card(let card): "card-\(card.id)"
    }
  }

  var isAdder: Bool {
    if case .adder = self { return true }
    return false
  }
}

extension Binding where Value == SessionSheet? {
  /// Drives a Bool-based opener (snapshot launch) from the shared sheet slot.
  var showsAdder: Binding<Bool> {
    Binding<Bool>(
      get: { wrappedValue?.isAdder == true },
      set: { shows in
        if shows {
          wrappedValue = .adder
        } else if wrappedValue?.isAdder == true {
          wrappedValue = nil
        }
      }
    )
  }
}
