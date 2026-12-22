import UIKit

@MainActor
enum ActiveWorkoutHaptics {
  private static let light = UIImpactFeedbackGenerator(style: .light)

  static func prepare() {
    light.prepare()
  }

  static func scrubTick() {
    light.impactOccurred(intensity: 0.7)
    light.prepare()
  }
}
