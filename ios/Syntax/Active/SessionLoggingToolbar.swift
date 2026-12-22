import SwiftUI

extension ToolbarContent {
  /// iOS 26 otherwise merges Finish into the menu's glass capsule and clips its label.
  @ToolbarContentBuilder
  func ownGlassBackground() -> some ToolbarContent {
    if #available(iOS 26, *) {
      sharedBackgroundVisibility(.hidden)
    } else {
      self
    }
  }
}
