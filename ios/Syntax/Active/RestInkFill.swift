import SwiftUI

struct RestInkFill: View {
  let progress: Double
  var scheme: ColorScheme
  var wash: Double = 0.14

  var body: some View {
    GeometryReader { proxy in
      Rectangle()
        .fill(DesignTokens.color(.ink1, scheme: scheme).opacity(wash))
        .frame(width: proxy.size.width * CGFloat(min(1, max(0, progress))))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
    .clipped()
    .allowsHitTesting(false)
    .accessibilityHidden(true)
  }
}
