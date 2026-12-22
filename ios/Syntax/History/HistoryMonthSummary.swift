import SwiftUI

struct HistoryMonthSummary: View {
  let section: HistoryMonthSection

  @PaletteScheme private var colorScheme
  @AppStorage(AppSettingsKey.units) private var unit = WeightUnit.kilograms

  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      Text(section.title)
        .font(DesignTokens.font(.title))
        .foregroundStyle(DesignTokens.color(.ink1, scheme: colorScheme))
        .accessibilityAddTraits(.isHeader)
      Text(section.summary(unit: unit))
        .font(DesignTokens.font(.label))
        .foregroundStyle(DesignTokens.color(.ink2, scheme: colorScheme))
        .frame(maxWidth: .infinity, alignment: .leading)
    }
    .accessibilityElement(children: .combine)
    .accessibilityIdentifier("history-month-\(section.key)")
  }
}
