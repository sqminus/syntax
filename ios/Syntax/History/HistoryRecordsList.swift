import SwiftUI

enum HistorySectionTab: String, CaseIterable, Identifiable {
  case workouts
  case records

  var id: String { rawValue }

  var title: String {
    switch self {
    case .workouts: String(localized: "Workouts")
    case .records: String(localized: "PRs")
    }
  }
}

enum HistoryRecordsCopy {
  static let searchPrompt = String(localized: "Search exercises")
  static let empty = String(localized: "No working sets yet.")
  static let noMatches = String(localized: "No matching exercises.")
}

/// Strava-style underline tab bar switching History between Workouts and PRs.
struct HistoryTabStrip: View {
  @Binding var selection: HistorySectionTab

  @PaletteScheme private var colorScheme

  var body: some View {
    HStack(spacing: 0) {
      ForEach(HistorySectionTab.allCases) { item in
        tabButton(item)
      }
    }
    .overlay(alignment: .bottom) {
      Rectangle()
        .fill(DesignTokens.color(.line, scheme: colorScheme))
        .frame(height: 1)
    }
  }

  private func tabButton(_ item: HistorySectionTab) -> some View {
    let selected = selection == item
    return Button {
      selection = item
    } label: {
      VStack(spacing: 0) {
        Text(item.title)
          .font(DesignTokens.font(.label))
          .foregroundStyle(
            DesignTokens.color(selected ? .ink1 : .ink2, scheme: colorScheme)
          )
          .frame(maxWidth: .infinity, minHeight: 42)
        Rectangle()
          .fill(selected ? DesignTokens.color(.accent, scheme: colorScheme) : .clear)
          .frame(height: 2)
      }
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityAddTraits(selected ? [.isSelected] : [])
    .accessibilityIdentifier("history-tab-\(item.rawValue)")
  }
}

struct HistoryRecordsList: View {
  let allRows: [HistoryRecordRow]
  let session: Int
  var query = ""

  @PaletteScheme private var colorScheme

  var body: some View {
    let visible = HistoryPersonalRecords.matching(allRows, query: query, includeLocalizedNames: true)
    VStack(alignment: .leading, spacing: 16) {
      if visible.isEmpty {
        emptyText
      } else {
        recordCards(visible)
      }
    }
  }

  private var emptyText: some View {
    Text(allRows.isEmpty ? HistoryRecordsCopy.empty : HistoryRecordsCopy.noMatches)
      .font(DesignTokens.font(.body))
      .foregroundStyle(DesignTokens.color(.ink2, scheme: colorScheme))
      .fixedSize(horizontal: false, vertical: true)
      .accessibilityIdentifier("history-pr-empty")
  }

  private func recordCards(_ visible: [HistoryRecordRow]) -> some View {
    LazyVStack(alignment: .leading, spacing: 12) {
      ForEach(visible) { row in
        HistoryRecordCard(row: row, session: session)
      }
    }
  }
}

private struct HistoryRecordCard: View {
  let row: HistoryRecordRow
  let session: Int

  @AppStorage(AppSettingsKey.units) private var preferredUnit = WeightUnit.kilograms
  @PaletteScheme private var colorScheme

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      NavigationLink(value: ExerciseProgressionRoute(name: row.name, session: session)) {
        header
      }
      .buttonStyle(.plain)
      .accessibilityHint("Shows session dates")
      .accessibilityIdentifier("history-pr-progression-\(row.id)")
      ForEach(row.units) { unit in
        unitBlock(unit)
      }
      ForEach(row.performances) { mark in
        fact(
          mark.performance.display(unit: preferredUnit), date: mark.date, fileName: mark.fileName,
          id: "\(mark.id)", title: mark.performance.recordTitle)
      }
    }
    .syntaxCard()
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier("history-pr-\(row.id)")
  }

  private var header: some View {
    HStack(spacing: DesignTokens.Spacing.md) {
      ExerciseThumbnail(name: row.name, size: 40)
      Text(ExerciseCatalog.localizedTitle(for: row.name))
        .font(DesignTokens.font(.body))
        .foregroundStyle(DesignTokens.color(.ink1, scheme: colorScheme))
        .accessibilityAddTraits(.isHeader)
        .frame(maxWidth: .infinity, alignment: .leading)
      HStack(spacing: DesignTokens.Spacing.xs) {
        Image(systemName: "calendar")
          .font(.footnote.weight(.semibold))
          .foregroundStyle(DesignTokens.color(.ink3, scheme: colorScheme))
        Image(systemName: "chevron.right")
          .font(.caption.weight(.semibold))
          .foregroundStyle(DesignTokens.color(.ink3, scheme: colorScheme))
      }
      .accessibilityHidden(true)
    }
    .contentShape(Rectangle())
  }

  private func unitBlock(_ unit: HistoryUnitRecord) -> some View {
    VStack(alignment: .leading, spacing: 0) {
      fact(
        "\(weightText(unit.bestSet.kilograms)) × \(unit.bestSet.reps)", date: unit.bestSet.date,
        fileName: unit.bestSet.fileName, id: "\(unit.id)-best-set")
      fact(
        "e1RM \(weightText(unit.bestEstimate.estimatedKilograms))",
        date: unit.bestEstimate.date, fileName: unit.bestEstimate.fileName,
        id: "\(unit.id)-estimate", secondary: true
      )
    }
  }

  private func weightText(_ kilograms: Double) -> String {
    let amount = WorkoutWorkingLoad.display(kilograms, unit: preferredUnit)
    return "\(WeightText.format(amount))\(preferredUnit.rawValue)"
  }

  @ViewBuilder
  private func fact(
    _ value: String, date: String?, fileName: String?, id: String,
    title: String? = nil, secondary: Bool = false
  ) -> some View {
    if let fileName {
      NavigationLink(value: HistoryWorkoutRoute(fileName: fileName, session: session)) {
        HStack(spacing: DesignTokens.Spacing.sm) {
          factLabel(value, date ?? HistoryCopy.noDate, title: title, secondary: secondary)
          Image(systemName: "chevron.right")
            .font(.footnote.weight(.semibold))
            .foregroundStyle(DesignTokens.color(.ink3, scheme: colorScheme))
            .accessibilityHidden(true)
        }
        .frame(minHeight: 44)
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityHint("Opens the workout")
      .accessibilityIdentifier("history-pr-source-\(row.id)-\(id)")
    } else {
      factLabel(value, date ?? HistoryCopy.noDate, title: title, secondary: secondary)
    }
  }

  private func factLabel(
    _ value: String, _ date: String, title: String?, secondary: Bool
  ) -> some View {
    return ViewThatFits(in: .horizontal) {
      HStack(alignment: .firstTextBaseline, spacing: DesignTokens.Spacing.sm) {
        factMetric(value, title: title, secondary: secondary)
          .fixedSize(horizontal: true, vertical: false)
        Spacer(minLength: DesignTokens.Spacing.sm)
        Text(date).fixedSize(horizontal: true, vertical: false)
      }
      VStack(alignment: .leading, spacing: 2) {
        factMetric(value, title: title, secondary: secondary)
        Text(date)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
    .font(DesignTokens.font(.caption))
    .foregroundStyle(DesignTokens.color(.ink2, scheme: colorScheme))
  }

  @ViewBuilder
  private func factMetric(_ value: String, title: String?, secondary: Bool) -> some View {
    if secondary {
      Text(value).monospacedDigit()
    } else {
      VStack(alignment: .leading, spacing: 2) {
        if let title { Text(title) }
        Text(value)
          .font(DesignTokens.font(.numeric).weight(.semibold))
          .foregroundStyle(DesignTokens.color(.ink1, scheme: colorScheme))
      }
    }
  }
}
