import SwiftUI

struct WatchIdleView: View {
  var body: some View {
    VStack(spacing: 10) {
      WatchEmblem()
      Text("Open iPhone")
        .font(.caption.weight(.medium))
        .foregroundStyle(WatchInk.mute)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
  }
}

struct WatchEmblem: View {
  var body: some View {
    ZStack {
      RoundedRectangle(cornerRadius: 3, style: .continuous)
        .stroke(WatchInk.ink, lineWidth: 2)
        .frame(width: 28, height: 28)
      Capsule()
        .fill(WatchInk.ink)
        .frame(width: 14, height: 3)
    }
    .accessibilityHidden(true)
  }
}
