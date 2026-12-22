import SwiftUI

struct RepeatLastButton: View {
  let action: () -> Void

  static let label = String(localized: "Repeat last")

  @PaletteScheme private var colorScheme

  var body: some View {
    Button(action: action) {
      HStack(spacing: DesignTokens.Spacing.md) {
        Text(Self.label)
          .font(DesignTokens.font(.body).weight(.semibold))
          .foregroundStyle(DesignTokens.color(.accent, scheme: colorScheme))
          .frame(maxWidth: .infinity, alignment: .leading)
        Image(systemName: "chevron.right")
          .font(.footnote.weight(.semibold))
          .foregroundStyle(DesignTokens.color(.ink3, scheme: colorScheme))
          .accessibilityHidden(true)
      }
    }
    .buttonStyle(RepeatLastButtonStyle())
    .accessibilityElement(children: .combine)
    .accessibilityIdentifier("train-repeat-last")
  }
}

private struct RepeatLastButtonStyle: ButtonStyle {
  @PaletteScheme private var colorScheme

  func makeBody(configuration: Configuration) -> some View {
    let shape = RoundedRectangle(cornerRadius: DesignTokens.radius(.card), style: .continuous)
    configuration.label
      .padding(.horizontal, DesignTokens.Spacing.lg)
      .padding(.vertical, DesignTokens.Spacing.md)
      .frame(minHeight: 48)
      .background(shape.fill(DesignTokens.color(.surface1, scheme: colorScheme)))
      .overlay(shape.strokeBorder(DesignTokens.color(.line, scheme: colorScheme), lineWidth: 0.5))
      .shadow(color: .black.opacity(colorScheme == .light ? 0.04 : 0), radius: 8, y: 2)
      .contentShape(shape)
      .opacity(configuration.isPressed ? 0.7 : 1)
  }
}
