import SwiftUI

struct LibraryDetailView: View {
  var row: LibraryRow
  var history: ExerciseHistoryIndex
  /// Set only for custom exercises; built-in ones have no delete.
  var deleteExercise: (@MainActor (String) async -> HistoryDeleteOutcome)?
  var onEdited: () -> Void = {}

  @PaletteScheme private var colorScheme
  @Environment(\.dismiss) private var dismiss
  @State private var pendingDelete: String?
  @State private var showsEditor = false
  @State private var editedExercise: CatalogExercise?
  @Environment(\.historyWorkoutActions) private var workoutActions
  @Environment(\.historyDelete) private var workoutDelete

  private var exercise: CatalogExercise { editedExercise ?? row.exercise }
  @State private var customHistory: (generation: Int, value: IndexedLibraryHistory)?
  @State private var progression: (generation: Int, points: [ExerciseProgressionPoint])?

  private var indexedHistory: IndexedLibraryHistory? {
    guard history.isLoaded else { return nil }
    if row.isCustom {
      return customHistory?.generation == history.generation ? customHistory?.value : nil
    }
    return history.libraryHistory(for: exercise)
  }

  var body: some View {
    exerciseScroll
      .syntaxScreenBackground(colorScheme)
      .task(id: historyTask) {
        guard row.isCustom, history.isLoaded else { return }
        if let result = await history.customLibraryHistory(for: exercise) {
          customHistory = (history.generation, result)
        }
      }
      .task(id: historyTask) {
        guard history.isLoaded else { return }
        let points = ExerciseProgression.points(
          in: history.sessionsNewestFirst,
          matching: LibraryHistory.nameMatcher(exercise.name, exercise: exercise),
          calendar: HistoryStatsDates.calendar)
        progression = (history.generation, points)
      }
      .navigationTitle(exercise.localizedName)
      .navigationBarTitleDisplayMode(.inline)
      .accessibilityIdentifier("library-detail")
      .toolbar {
        if deleteExercise != nil {
          ToolbarItem(placement: .topBarTrailing) { actionsMenu }
        }
      }
      .sheet(isPresented: $showsEditor) {
        LibraryCustomEditSheet(exercise: exercise) { updated in
          customHistory = nil
          progression = nil
          editedExercise = updated
          onEdited()
        }
      }
      .confirmDeleteFlow(
        .exercise, pending: $pendingDelete,
        perform: { name in await deleteExercise?(name) ?? .failed(LibraryDeleteCopy.failed) },
        onDeleted: { dismiss() })
  }

  private var exerciseScroll: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: DesignTokens.Spacing.lg) {
        ExerciseDemonstration(exercise: exercise)
        badges
        ExerciseInstructions(exercise: exercise)
        if let indexed = indexedHistory {
          historyCard(indexed.facts)
          if !indexed.recent.isEmpty {
            LibrarySessionHistoryCard(
              entries: indexed.recent, workoutDestination: workoutDestination)
          }
        }
      }
      .frame(maxWidth: 680, alignment: .leading)
      .frame(maxWidth: .infinity)
      .padding(DesignTokens.Spacing.lg)
    }
  }

  private var actionsMenu: some View {
    Menu {
      Button("Edit", systemImage: "pencil") { ModalHandoff.afterMenu { showsEditor = true } }
        .accessibilityIdentifier("library-detail-edit")
      Button(DeleteCopy.exercise.action, systemImage: "trash", role: .destructive) {
        ModalHandoff.afterMenu { pendingDelete = exercise.name }
      }
      .accessibilityIdentifier("library-detail-delete")
    } label: {
      Image(systemName: "ellipsis")
    }
    .accessibilityLabel("Exercise actions")
    .accessibilityIdentifier("library-detail-menu")
  }

  private var historyTask: HistoryTask {
    HistoryTask(generation: history.generation, exercise: exercise)
  }

  private struct HistoryTask: Equatable {
    var generation: Int
    var exercise: CatalogExercise
  }

  private func workoutDestination(_ fileName: String) -> LibraryWorkoutDestination? {
    guard let workout = workoutActions?.workout(fileName) else { return nil }
    return LibraryWorkoutDestination(
      workout: workout, actions: workoutActions, delete: workoutDelete)
  }

  private var badges: some View {
    ScrollView(.horizontal, showsIndicators: false) {
      HStack(spacing: DesignTokens.Spacing.sm) {
        badge(
          typeLabel,
          tint: DesignTokens.color(ExerciseCategory(exercise).color, scheme: colorScheme))
        if !equipment.isEmpty {
          badge(equipment, tint: DesignTokens.color(.ink2, scheme: colorScheme))
        }
        if row.isCustom {
          badge(String(localized: "Custom"), tint: DesignTokens.color(.accent, scheme: colorScheme))
        }
      }
    }
    .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
  }

  private func historyCard(_ facts: LibraryHistoryFacts) -> some View {
    VStack(alignment: .leading, spacing: DesignTokens.Spacing.sm) {
      SyntaxStatStrip(
        [
          .init(label: String(localized: "Sessions"), value: "\(facts.sessionCount)"),
          .init(label: String(localized: "Best"), value: facts.bestSet?.line ?? "—", valueLineLimit: nil),
        ],
        accessibilityIdentifier: "library-history-stats")
      if let points = progressionPoints {
        progressionLink(points)
          .syntaxCard(padding: DesignTokens.Spacing.md)
      }
    }
  }

  private var progressionPoints: [ExerciseProgressionPoint]? {
    guard let progression, progression.generation == history.generation,
      !progression.points.isEmpty
    else { return nil }
    return progression.points
  }

  private func progressionLink(_ points: [ExerciseProgressionPoint]) -> some View {
    NavigationLink {
      ExerciseProgressionView(
        name: exercise.name, points: points, session: workoutActions?.sessionID)
    } label: {
      HStack(spacing: DesignTokens.Spacing.sm) {
        Text("Session dates")
          .font(DesignTokens.font(.body))
          .foregroundStyle(DesignTokens.color(.ink1, scheme: colorScheme))
        Spacer(minLength: 0)
        Image(systemName: "chevron.right")
          .font(.footnote.weight(.semibold))
          .foregroundStyle(DesignTokens.color(.ink3, scheme: colorScheme))
          .accessibilityHidden(true)
      }
      .frame(minHeight: 44)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityIdentifier("library-progression")
  }

  private var typeLabel: String {
    switch exercise.type {
    case .strength: String(localized: "Strength")
    case .timed: String(localized: "Timed")
    case .cardio: String(localized: "Cardio")
    }
  }

  private var equipment: String {
    exercise.localizedEquipment.trimmingCharacters(in: .whitespacesAndNewlines)
  }

  private func badge(_ text: String, tint: Color) -> some View {
    HStack(spacing: 6) {
      Circle()
        .fill(tint)
        .frame(width: 7, height: 7)
        .accessibilityHidden(true)
      Text(text)
        .font(DesignTokens.font(.label))
        .foregroundStyle(DesignTokens.color(.ink1, scheme: colorScheme))
        .lineLimit(1)
    }
    .padding(.horizontal, 10)
    .padding(.vertical, 5)
    .background(Capsule().fill(DesignTokens.color(.surface2, scheme: colorScheme)))
  }
}
