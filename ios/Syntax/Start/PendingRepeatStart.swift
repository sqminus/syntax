import SwiftUI

/// Hands a repeat or scheduled plan picked on another tab to Train's own start flow, in-progress prompt included.
struct PendingRepeatStart: ViewModifier {
  @Binding var request: TrainStartChoice?
  var start: (TrainStartChoice) -> Void

  func body(content: Content) -> some View {
    content.onChange(of: request, initial: true) { _, plan in
      guard let plan else { return }
      request = nil
      start(plan)
    }
  }
}
