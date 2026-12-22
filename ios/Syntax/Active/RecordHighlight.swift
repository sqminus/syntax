import SwiftUI

/// A brief warm glow behind the PR badge right after the set that earned it.
/// Reduce Motion keeps the glow and drops the scale.
struct RecordHighlight: ViewModifier {
  var pulse: Int

  @PaletteScheme private var colorScheme
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var lit = false

  func body(content: Content) -> some View {
    content
      .background {
        RoundedRectangle(cornerRadius: 6, style: .continuous)
          .fill(DesignTokens.color(.yellow, scheme: colorScheme).opacity(lit ? 0.35 : 0))
          .padding(-3)
          .allowsHitTesting(false)
      }
      .scaleEffect(lit && !reduceMotion ? 1.12 : 1)
      .task(id: pulse) { await glow() }
  }

  // A record logged this session only; a card that opens on an earlier PR stays quiet.
  private func glow() async {
    guard pulse > 0 else { return }
    withAnimation(reduceMotion ? .easeIn(duration: 0.15) : .spring(duration: 0.3, bounce: 0.4)) {
      lit = true
    }
    try? await Task.sleep(for: .seconds(1.4))
    withAnimation(.easeOut(duration: 0.8)) { lit = false }
  }
}
