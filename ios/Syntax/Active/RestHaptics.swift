import UIKit

enum RestRhythm {
  static let warningSeconds = 10
}

@MainActor
enum RestHaptics {
  static func play(_ cue: RestTimerModel.Cue) {
    switch cue {
    case .warning:
      UIImpactFeedbackGenerator(style: .soft).impactOccurred()
    case .completed:
      UIImpactFeedbackGenerator(style: .heavy).impactOccurred()
    }
  }
}
