import SwiftUI

/// What the mid-workout records sheet shows for one exercise, catalog or ad hoc.
struct ExerciseRecordsSummary: Equatable, Sendable {
  static let recentLimit = 5

  var facts = LibraryHistoryFacts(sessionCount: 0, bestSet: nil)
  var recent: [LibrarySessionEntry] = []
  @MainActor
  static func make(
    named name: String, exercise: CatalogExercise?, history: ExerciseHistoryIndex
  ) -> ExerciseRecordsSummary {
    guard history.isLoaded else { return ExerciseRecordsSummary() }
    let indexed = history.libraryHistory(named: name, exercise: exercise)
    return ExerciseRecordsSummary(
      facts: indexed.facts, recent: Array(indexed.recent.prefix(recentLimit)))
  }
}

/// Best set and recent sessions for the exercise being logged.
struct ExerciseRecordsSheet: View {
  let name: String
  var history: ExerciseHistoryIndex
  var exercise: CatalogExercise?

  @PaletteScheme private var colorScheme
  @Environment(\.dismiss) private var dismiss
  @State private var summary: (generation: Int, value: ExerciseRecordsSummary)?

  private var current: ExerciseRecordsSummary? {
    guard let summary, summary.generation == history.generation else { return nil }
    return summary.value
  }

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.lg) {
          heading
          if let current {
            ExerciseRecordsContent(summary: current)
          }
        }
        .frame(maxWidth: 680, alignment: .leading)
        .frame(maxWidth: .infinity)
        .padding(DesignTokens.Spacing.lg)
      }
      .syntaxScreenBackground(colorScheme)
      .navigationTitle("Exercise & PRs")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .topBarTrailing) {
          Button("Done") { dismiss() }
            .font(DesignTokens.font(.label))
            .foregroundStyle(DesignTokens.color(.ink1, scheme: colorScheme))
            .tint(DesignTokens.color(.ink1, scheme: colorScheme))
            .accessibilityIdentifier("exercise-records-done")
        }
      }
    }
    .task(id: history.generation) {
      summary = (
        history.generation,
        ExerciseRecordsSummary.make(named: name, exercise: exercise, history: history)
      )
    }
    .accessibilityIdentifier("exercise-records-sheet")
  }

  private var heading: some View {
    HStack(spacing: DesignTokens.Spacing.md) {
      ExerciseThumbnail(exercise: exercise, size: 44)
      Text(name)
        .font(DesignTokens.font(.title))
        .foregroundStyle(DesignTokens.color(.ink1, scheme: colorScheme))
        .accessibilityAddTraits(.isHeader)
        .accessibilityIdentifier("exercise-records-name")
    }
  }
}

private struct ExerciseRecordsContent: View {
  let summary: ExerciseRecordsSummary

  @PaletteScheme private var colorScheme

  var body: some View {
    SyntaxStatStrip(
      [
        .init(label: "Sessions", value: "\(summary.facts.sessionCount)"),
        .init(label: "Best", value: summary.facts.bestSet?.line ?? "—", valueLineLimit: nil),
      ],
      accessibilityIdentifier: "exercise-records-stats")
    if summary.recent.isEmpty {
      Text("No earlier sessions for this exercise yet.")
        .font(DesignTokens.font(.body))
        .foregroundStyle(DesignTokens.color(.ink2, scheme: colorScheme))
        .syntaxCard()
        .accessibilityIdentifier("exercise-records-no-history")
    } else {
      LibrarySessionHistoryCard(entries: summary.recent)
    }
  }
}
