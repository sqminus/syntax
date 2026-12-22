import SwiftUI

struct WatchHeartRateCorner: View {
  let heartRate: Int?

  var body: some View {
    if let label = WatchHeartRateDisplay.label(heartRate) {
      Text(label)
        .font(.caption2.weight(.medium).monospacedDigit())
        .foregroundStyle(WatchInk.mute)
        .accessibilityLabel("Heart rate \(WatchHeartRateDisplay.beatsPerMinute(heartRate) ?? 0)")
    }
  }
}
