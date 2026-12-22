import SwiftUI

/// Form guide for the exercise being logged: poses, what it trains, and recent sessions.
struct ExerciseGuideSheet: View {
  let name: String
  var history: ExerciseHistoryIndex
  var exercise: CatalogExercise?

  @PaletteScheme private var colorScheme
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.lg) {
          heading
          if let exercise {
            ExerciseDemonstration(exercise: exercise)
            ExerciseGuideBadges(exercise: exercise)
            ExerciseInstructions(exercise: exercise)
          }
          personalBest
          recentSessions
        }
        .frame(maxWidth: 680, alignment: .leading)
        .frame(maxWidth: .infinity)
        .padding(DesignTokens.Spacing.lg)
      }
      .syntaxScreenBackground(colorScheme)
      .navigationTitle("Form guide")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .topBarTrailing) {
          Button("Done") { dismiss() }
            .font(DesignTokens.font(.label))
            .foregroundStyle(DesignTokens.color(.ink1, scheme: colorScheme))
            .tint(DesignTokens.color(.ink1, scheme: colorScheme))
            .accessibilityIdentifier("exercise-guide-done")
        }
      }
    }
    .accessibilityIdentifier("exercise-guide-sheet")
  }

  private var heading: some View {
    HStack(spacing: DesignTokens.Spacing.md) {
      ExerciseThumbnail(exercise: exercise, size: 44)
      Text(ExerciseCatalog.localizedTitle(for: name))
        .font(DesignTokens.font(.title))
        .foregroundStyle(DesignTokens.color(.ink1, scheme: colorScheme))
        .accessibilityAddTraits(.isHeader)
        .accessibilityIdentifier("exercise-guide-name")
    }
  }

  @ViewBuilder
  private var personalBest: some View {
    if history.isLoaded,
      let best = history.libraryHistory(named: name, exercise: exercise).facts.bestSet
    {
      Text("Best set: \(best.line)")
        .font(DesignTokens.font(.body))
        .foregroundStyle(DesignTokens.color(.ink1, scheme: colorScheme))
        .syntaxCard()
    }
  }

  @ViewBuilder
  private var recentSessions: some View {
    let entries = ExerciseGuideHistory.entries(named: name, in: history, exercise: exercise)
    if !entries.isEmpty {
      LibrarySessionHistoryCard(entries: entries)
    } else if history.isLoaded {
      Text("No earlier sessions for this exercise yet.")
        .font(DesignTokens.font(.body))
        .foregroundStyle(DesignTokens.color(.ink2, scheme: colorScheme))
        .syntaxCard()
        .accessibilityIdentifier("exercise-guide-no-history")
    }
  }
}

/// Recent sessions shown in the guide; fewer than the Library so the sheet stays short.
enum ExerciseGuideHistory {
  static let limit = 5

  static func entries(
    named name: String, in history: ExerciseHistoryIndex, exercise: CatalogExercise? = nil
  )
    -> [LibrarySessionEntry]
  {
    guard history.isLoaded else { return [] }
    let recent = history.libraryHistory(named: name, exercise: exercise).recent
    return Array(recent.prefix(limit))
  }
}

/// Muscle group and equipment as quiet tiles tinted by the exercise category.
private struct ExerciseGuideBadges: View {
  let exercise: CatalogExercise

  @PaletteScheme private var colorScheme

  var body: some View {
    HStack(spacing: DesignTokens.Spacing.sm) {
      badge(
        exercise.localizedGroup,
        systemImage: "figure.strengthtraining.traditional",
        tone: ExerciseCategory(exercise).color)
      badge(equipment, systemImage: "dumbbell", tone: .ink2)
    }
    .accessibilityElement(children: .combine)
    .accessibilityIdentifier("exercise-guide-badges")
  }

  private var equipment: String {
    let text = exercise.equipment.trimmingCharacters(in: .whitespacesAndNewlines)
    return text.isEmpty ? String(localized: "No equipment") : exercise.localizedEquipment
  }

  private func badge(_ text: String, systemImage: String, tone: DesignTokens.ColorName)
    -> some View
  {
    Label(text, systemImage: systemImage)
      .font(DesignTokens.font(.label))
      .foregroundStyle(DesignTokens.color(.ink1, scheme: colorScheme))
      .labelStyle(ExerciseGuideBadgeLabelStyle(tint: DesignTokens.color(tone, scheme: colorScheme)))
      .lineLimit(1)
      .padding(.horizontal, DesignTokens.Spacing.md)
      .frame(minHeight: 32)
      .background(
        RoundedRectangle(cornerRadius: 8, style: .continuous)
          .fill(DesignTokens.color(.surface2, scheme: colorScheme))
      )
  }
}

private struct ExerciseGuideBadgeLabelStyle: LabelStyle {
  let tint: Color

  func makeBody(configuration: Configuration) -> some View {
    HStack(spacing: 6) {
      configuration.icon.foregroundStyle(tint)
      configuration.title
    }
  }
}
