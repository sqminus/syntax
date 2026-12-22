import SwiftUI

enum AddExerciseFilter: Hashable {
  case all
  case muscle(MuscleGroup)
  case cardio

  static let shown: [AddExerciseFilter] =
    [.all] + [MuscleGroup.chest, .back, .legs, .shoulders, .arms, .core].map(Self.muscle) + [
      .cardio
    ]

  var title: String {
    switch self {
    case .all: "All"
    case .muscle(let group): group.rawValue.capitalized
    case .cardio: "Cardio"
    }
  }

  func results(in catalog: [CatalogExercise], query: String) -> [CatalogExercise] {
    switch self {
    case .all: CatalogSearch.results(in: catalog, query: query)
    case .muscle(let group): CatalogSearch.results(in: catalog, query: query, group: group)
    case .cardio: CatalogSearch.results(in: catalog.filter { $0.type == .cardio }, query: query)
    }
  }
}

struct AddExerciseChip: View {
  let title: String
  let selected: Bool
  let action: () -> Void

  @PaletteScheme private var colorScheme

  var body: some View {
    Button(action: action) {
      Text(title)
        .font(DesignTokens.font(.label))
        .foregroundStyle(DesignTokens.color(selected ? .onAccent : .ink1, scheme: colorScheme))
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(
          Capsule().fill(DesignTokens.color(selected ? .accent : .surface2, scheme: colorScheme))
        )
        .contentShape(Capsule())
    }
    .buttonStyle(.plain)
    .accessibilityAddTraits(selected ? .isSelected : [])
  }
}

/// One catalog exercise. `selected` is nil when a tap picks straight away.
struct AddExerciseRow: View {
  let exercise: CatalogExercise
  let query: String
  let selected: Bool?
  let action: () -> Void

  @PaletteScheme private var colorScheme

  var body: some View {
    Button(action: action) {
      HStack(spacing: DesignTokens.Spacing.md) {
        ExerciseThumbnail(exercise: exercise)
        details
        if let selected {
          checkmark(selected)
        }
      }
      .padding(.horizontal, DesignTokens.Spacing.md)
      .padding(.vertical, 10)
      .background(
        RoundedRectangle(cornerRadius: DesignTokens.radius(.card), style: .continuous)
          .fill(DesignTokens.color(.surface1, scheme: colorScheme))
      )
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityIdentifier(exercise.name)
    .accessibilityLabel(exercise.name)
    .accessibilityAddTraits(selected == true ? .isSelected : [])
  }

  private var details: some View {
    VStack(alignment: .leading, spacing: 4) {
      Text(SearchHighlight.text(exercise.name, query: query))
        .font(DesignTokens.font(.body))
        .foregroundStyle(DesignTokens.color(.ink1, scheme: colorScheme))
        .frame(maxWidth: .infinity, alignment: .leading)
      HStack(spacing: 6) {
        tag(exercise.muscleGroup.rawValue.capitalized)
        if !exercise.equipment.isEmpty {
          tag(exercise.equipment.capitalized)
        }
      }
    }
  }

  private func checkmark(_ selected: Bool) -> some View {
    Image(systemName: selected ? "checkmark.circle.fill" : "circle")
      .font(.title3)
      .foregroundStyle(DesignTokens.color(selected ? .accent : .ink3, scheme: colorScheme))
      .accessibilityHidden(true)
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
