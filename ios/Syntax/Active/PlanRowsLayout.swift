import SwiftUI

enum PlanRowsLayout: Equatable {
  case reorderList
  case accessibleStack

  static func choosing(_ size: DynamicTypeSize) -> PlanRowsLayout {
    size.isAccessibilitySize ? .accessibleStack : .reorderList
  }

  static func bottomClearance(for size: DynamicTypeSize) -> CGFloat {
    guard choosing(size) == .accessibleStack else { return 0 }
    return accessibleBottomClearance
  }

  // The tab bar covers the end of the session at accessibility sizes.
  static let accessibleBottomClearance: CGFloat = 64
}
