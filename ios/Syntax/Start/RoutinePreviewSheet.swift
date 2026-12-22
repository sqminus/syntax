import SwiftUI

enum RoutinePreviewLoad {
  case loading
  case loaded(RoutineFile)
  case loadFailed

  var routine: RoutineFile? {
    if case .loaded(let routine) = self { return routine }
    return nil
  }
}

/// What a routine looks like before it starts: every movement, with a way to start or delete it.
struct RoutinePreviewSheet: View {
  enum Choice: Equatable {
    case start
    case delete
  }

  let title: String
  let preview: RoutinePreviewLoad
  let retry: () -> Void
  let choose: (Choice?) -> Void

  @PaletteScheme private var colorScheme

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.lg) {
          header
          exerciseList
          actions
        }
        .padding(DesignTokens.Spacing.lg)
      }
      .syntaxScreenBackground(colorScheme)
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .topBarTrailing) {
          Button("Done") { choose(nil) }
            .font(DesignTokens.font(.label))
            .foregroundStyle(ink1)
            .tint(ink1)
            .accessibilityIdentifier("routine-preview-done")
        }
      }
    }
    .presentationDetents([.medium, .large])
    .presentationDragIndicator(.visible)
    .accessibilityIdentifier("routine-preview")
  }

  private var ink1: Color { DesignTokens.color(.ink1, scheme: colorScheme) }

  private var exercises: [NextWorkoutExercise] { preview.routine?.exercises ?? [] }

  private var header: some View {
    VStack(alignment: .leading, spacing: DesignTokens.Spacing.xs) {
      Text(title)
        .font(DesignTokens.font(.cardTitle))
        .foregroundStyle(ink1)
        .accessibilityAddTraits(.isHeader)
        .accessibilityIdentifier("routine-preview-title")
      if preview.routine != nil {
        Text(RoutinePreviewText.count(exercises.count))
          .font(DesignTokens.font(.caption).monospacedDigit())
          .foregroundStyle(DesignTokens.color(.ink3, scheme: colorScheme))
      }
    }
  }

  @ViewBuilder
  private var exerciseList: some View {
    if case .loadFailed = preview {
      VStack(alignment: .leading, spacing: DesignTokens.Spacing.sm) {
        Text("Could not load this routine.")
          .font(DesignTokens.font(.body))
          .foregroundStyle(DesignTokens.color(.ink2, scheme: colorScheme))
        Button("Retry", action: retry)
          .buttonStyle(.syntaxSecondary(fullWidth: false))
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .syntaxCard(padding: DesignTokens.Spacing.lg)
    } else if case .loading = preview {
      ProgressView()
        .frame(maxWidth: .infinity)
        .syntaxCard(padding: DesignTokens.Spacing.lg)
    } else if exercises.isEmpty {
      Text("This routine has no exercises.")
        .font(DesignTokens.font(.body))
        .foregroundStyle(DesignTokens.color(.ink2, scheme: colorScheme))
        .frame(maxWidth: .infinity, alignment: .leading)
        .syntaxCard(padding: DesignTokens.Spacing.md)
    } else {
      VStack(alignment: .leading, spacing: DesignTokens.Spacing.md) {
        ForEach(Array(exercises.enumerated()), id: \.offset) { _, exercise in
          exerciseRow(exercise)
        }
      }
      .syntaxCard(padding: DesignTokens.Spacing.md)
    }
  }

  private func exerciseRow(_ exercise: NextWorkoutExercise) -> some View {
    HStack(spacing: DesignTokens.Spacing.md) {
      ExerciseThumbnail(name: exercise.name, size: 40)
      VStack(alignment: .leading, spacing: 2) {
        Text(exercise.name)
          .font(DesignTokens.font(.body))
          .foregroundStyle(ink1)
        if let subtitle = exercise.target ?? RoutinePreviewText.subtitle(exercise.name) {
          Text(subtitle)
            .font(DesignTokens.font(.caption).monospacedDigit())
            .foregroundStyle(DesignTokens.color(.ink2, scheme: colorScheme))
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
    .accessibilityElement(children: .combine)
    .accessibilityIdentifier("routine-preview-exercise-\(exercise.name)")
  }

  private var actions: some View {
    VStack(spacing: DesignTokens.Spacing.sm) {
      Button {
        choose(.start)
      } label: {
        Label("Start workout", systemImage: "play.fill")
      }
      .buttonStyle(.syntaxPrimary(fullWidth: true))
      .disabled(exercises.isEmpty)
      .accessibilityIdentifier("routine-preview-start")
      Button("Delete routine", role: .destructive) { choose(.delete) }
        .buttonStyle(.plain)
        .font(DesignTokens.font(.label))
        .foregroundStyle(DesignTokens.color(.red, scheme: colorScheme))
        .frame(maxWidth: .infinity, minHeight: 44)
        .contentShape(Rectangle())
        .accessibilityIdentifier("routine-preview-delete")
    }
  }
}

enum RoutinePreviewText {
  static func count(_ count: Int) -> String {
    HistoryListCopy.count(count, one: "exercise", many: "exercises")
  }

  /// Muscle and equipment for catalog movements; custom names have none.
  static func subtitle(_ name: String) -> String? {
    guard let exercise = ExerciseIllustration.exercise(named: name) else { return nil }
    let muscle = exercise.primaryMuscles.first ?? exercise.muscleGroup.rawValue
    let parts = [capitalized(muscle), capitalized(exercise.equipment)].filter { !$0.isEmpty }
    return parts.isEmpty ? nil : parts.joined(separator: " · ")
  }

  private static func capitalized(_ text: String) -> String {
    text.prefix(1).uppercased() + text.dropFirst()
  }
}
