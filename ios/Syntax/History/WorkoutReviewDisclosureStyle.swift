import SwiftUI

struct WorkoutReviewDisclosureStyle: DisclosureGroupStyle {
  let id: String
  @PaletteScheme private var colorScheme

  func makeBody(configuration: Configuration) -> some View {
    VStack(alignment: .leading, spacing: 0) {
      Button {
        configuration.isExpanded.toggle()
      } label: {
        HStack(spacing: DesignTokens.Spacing.sm) {
          configuration.label
            .frame(maxWidth: .infinity, alignment: .leading)
          Image(systemName: configuration.isExpanded ? "chevron.down" : "chevron.right")
            .font(.footnote.weight(.semibold))
            .foregroundStyle(DesignTokens.color(.ink2, scheme: colorScheme))
            .accessibilityHidden(true)
        }
        .frame(minHeight: 44)
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityValue(configuration.isExpanded ? "Expanded" : "Collapsed")
      .accessibilityIdentifier(id)
      if configuration.isExpanded {
        configuration.content
      }
    }
  }
}
