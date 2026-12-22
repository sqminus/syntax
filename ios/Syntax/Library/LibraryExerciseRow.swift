import SwiftUI

/// Training category behind each exercise's fallback badge colour.
enum ExerciseCategory: Equatable {
  case push
  case pull
  case legs
  case cardio
  case core

  init(_ exercise: CatalogExercise) {
    if exercise.type == .cardio {
      self = .cardio
      return
    }
    switch exercise.muscleGroup {
    case .chest, .shoulders: self = .push
    case .back: self = .pull
    case .legs: self = .legs
    case .core: self = .core
    case .arms: self = exercise.primaryMuscles.contains("triceps") ? .push : .pull
    }
  }

  var color: DesignTokens.ColorName {
    switch self {
    case .push: .catPush
    case .pull: .catPull
    case .legs: .catLegs
    case .cardio: .catCardio
    case .core: .catCore
    }
  }
}

struct LibraryExerciseRow: View {
  let row: LibraryRow
  let query: String

  @PaletteScheme private var colorScheme

  var body: some View {
    HStack(spacing: DesignTokens.Spacing.md) {
      ExerciseThumbnail(exercise: row.exercise)
      VStack(alignment: .leading, spacing: DesignTokens.Spacing.xs) {
        Text(SearchHighlight.text(row.exercise.localizedName, query: query))
          .font(DesignTokens.font(.body))
          .foregroundStyle(DesignTokens.color(.ink1, scheme: colorScheme))
        if let alias = row.exercise.localizedName == row.exercise.name
          ? CatalogSearch.matchedAlias(for: row.exercise, query: query) : row.exercise.name
        {
          Text(SearchHighlight.text(alias, query: query))
            .font(DesignTokens.font(.caption))
            .foregroundStyle(DesignTokens.color(.ink2, scheme: colorScheme))
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      if !row.exercise.equipment.isEmpty {
        tag(row.exercise.localizedEquipment)
      }
      if row.isCustom {
        tag(String(localized: "Custom"))
          .accessibilityIdentifier("library-custom-\(row.exercise.name)")
      }
    }
  }

  private func tag(_ text: String) -> some View {
    Text(text)
      .font(DesignTokens.font(.caption))
      .foregroundStyle(DesignTokens.color(.ink2, scheme: colorScheme))
      .lineLimit(1)
      .padding(.horizontal, 6)
      .padding(.vertical, 2)
      .background(Capsule().fill(DesignTokens.color(.surface2, scheme: colorScheme)))
  }
}
