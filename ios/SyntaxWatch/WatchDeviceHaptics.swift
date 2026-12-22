import WatchKit

@MainActor
final class WatchDeviceHaptics: WatchHapticPlaying {
  func play(_ haptic: WatchRestHaptic) {
    switch haptic {
    case .warning:
      WKInterfaceDevice.current().play(.click)
    case .completed:
      WKInterfaceDevice.current().play(.notification)
    case .personalRecord:
      let device = WKInterfaceDevice.current()
      device.play(.notification)
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.09) {
        device.play(.success)
      }
    }
  }
}

extension WatchSessionModel {
  static func live() -> WatchSessionModel {
    WatchSessionModel(
      link: WatchConnectivityClient(), health: WatchHealthSession(), haptics: WatchDeviceHaptics())
  }
}
