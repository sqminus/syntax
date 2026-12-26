import SwiftUI

struct HistoryWorkoutCard: View {
  let card: HistoryCardFacts

  @PaletteScheme private var colorScheme
  @AppStorage(AppSettingsKey.units) private var unit = WeightUnit.kilograms

  var body: some View {
    HStack(alignment: .center, spacing: DesignTokens.Spacing.md) {
      dateColumn
      Rectangle()
        .fill(color(.line))
        .frame(width: 0.5)
        .padding(.vertical, 2)
        .accessibilityHidden(true)
      details
    }
    .fixedSize(horizontal: false, vertical: true)
    .contentShape(Rectangle())
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(accessibilityText)
  }

  private var dateColumn: some View {
    VStack(spacing: 2) {
      Text(card.dayNumber.isEmpty ? "–" : card.dayNumber)
        .font(.system(size: 22, weight: .bold).monospacedDigit())
        .foregroundStyle(color(.ink1))
      Text(card.weekday)
        .font(.system(size: 10, weight: .semibold))
        .tracking(DesignTokens.labelTracking)
        .foregroundStyle(color(.ink3))
    }
    .frame(minWidth: 36)
  }

  private var details: some View {
    VStack(alignment: .leading, spacing: 4) {
      HStack(spacing: DesignTokens.Spacing.sm) {
        if let category = ExerciseCategory.dominant(card.exerciseNames) {
          Circle()
            .fill(color(category.color))
            .frame(width: 8, height: 8)
        }
        Text(card.title)
          .font(DesignTokens.font(.cardTitle))
          .foregroundStyle(color(.ink1))
          .lineLimit(2)
      }
      Text(HistoryCardText.metrics(card, unit: unit))
        .font(DesignTokens.font(.label).weight(.regular).monospacedDigit())
        .foregroundStyle(color(.ink2))
        .lineLimit(1)
        .minimumScaleFactor(0.9)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  private var accessibilityText: String {
    let date = [card.weekday, card.dayNumber].filter { !$0.isEmpty }.joined(separator: " ")
    return [date, card.title, HistoryCardText.stats(card, unit: unit), HistoryCardText.names(card)]
      .filter { !$0.isEmpty }
      .joined(separator: ", ")
  }

  private func color(_ name: DesignTokens.ColorName) -> Color {
    DesignTokens.color(name, scheme: colorScheme)
  }
}
