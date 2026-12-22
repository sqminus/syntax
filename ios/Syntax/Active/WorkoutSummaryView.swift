import Foundation
import SwiftUI

private struct WorkoutFinishKey: EnvironmentKey {
  static let defaultValue: WorkoutFinishModel? = nil
}

extension EnvironmentValues {
  var workoutFinish: WorkoutFinishModel? {
    get { self[WorkoutFinishKey.self] }
    set { self[WorkoutFinishKey.self] = newValue }
  }
}

struct WorkoutSummaryView: View {
  var title: String = ""
  let exercises: [ExerciseRecord]
  let duration: String
  let done: () -> Void
  var priorBests: [String: ExerciseBests] = [:]
  var onRoutineSaved: (String) -> Void = { _ in }
  var repeatWorkout: (() -> Void)?

  @PaletteScheme private var colorScheme
  @AppStorage(AppSettingsKey.units) private var unit = WeightUnit.kilograms
  @Environment(\.dynamicTypeSize) private var typeSize
  @Environment(\.workoutFinish) private var finishModel
  @State private var shareImage: ShareImageItem?
  @State private var appeared = false

  var body: some View {
    let stats = SummaryStats.make(exercises: exercises, duration: duration, unit: unit)
    ScrollView {
      VStack(alignment: .leading, spacing: DesignTokens.Spacing.lg) {
        headline(stats)
        sessionNote
        records
        if !stats.exercises.isEmpty {
          DisclosureGroup {
            exerciseLines(stats.exercises)
              .padding(.top, DesignTokens.Spacing.sm)
          } label: {
            Text("Exercises")
              .font(DesignTokens.font(.cardTitle))
              .foregroundStyle(DesignTokens.color(.ink1, scheme: colorScheme))
          }
          .disclosureGroupStyle(WorkoutReviewDisclosureStyle(id: "summary-exercises"))
        }
        shareButton(stats)
        reuseActions
      }
      .padding(DesignTokens.Spacing.lg)
      .frame(maxWidth: 680, alignment: .leading)
      .frame(maxWidth: .infinity)
    }
    .safeAreaInset(edge: .bottom, spacing: 0) {
      doneBar
    }
    .syntaxScreenBackground(colorScheme)
    .sheet(item: $shareImage) { item in
      ActivityShareSheet(items: [item.image])
        .presentationDetents([.medium, .large])
    }
    .modifier(SnapshotShareCardPreview(card: shareContent(stats)))
  }

  @ViewBuilder
  private var sessionNote: some View {
    if let finishModel, let workout = finishModel.savedWorkout {
      SessionNoteControl(
        note: workout.parsed?.sessionNote, canEdit: workout.isEditable,
        id: "summary-session-note", reload: finishModel.reloadSavedNote
      ) { await finishModel.updateSavedNote($0) }
    }
  }

  private var reuseActions: some View {
    VStack(alignment: .leading, spacing: DesignTokens.Spacing.sm) {
      SaveRoutineControl(
        exercises: exercises.map(NextWorkoutExercise.init(logged:)),
        defaultName: workoutName == RoutineGenerator.freestyleTitle ? "" : workoutName,
        onSaved: onRoutineSaved)
      if let repeatWorkout {
        Button(
          HistoryWorkoutCopy.repeatWorkout, systemImage: "arrow.counterclockwise",
          action: repeatWorkout
        )
        .buttonStyle(.syntaxSecondary(fullWidth: true))
        .accessibilityIdentifier("summary-repeat")
      }
    }
  }

  private var doneBar: some View {
    VStack(spacing: 0) {
      Divider()
      Button("Done", action: done)
        .buttonStyle(.syntaxPrimary(fullWidth: true))
        .accessibilityIdentifier("summary-done")
        .padding(DesignTokens.Spacing.lg)
        .frame(maxWidth: 680)
    }
    .frame(maxWidth: .infinity)
    .syntaxScreenBackground(colorScheme)
  }

  private func headline(_ stats: SummaryStats) -> some View {
    VStack(alignment: .leading, spacing: DesignTokens.Spacing.md) {
      Image(systemName: "checkmark.circle.fill")
        .font(DesignTokens.font(.title))
        .symbolRenderingMode(.palette)
        .foregroundStyle(
          DesignTokens.color(.onGreen, scheme: colorScheme),
          DesignTokens.color(.green, scheme: colorScheme)
        )
        .sensoryFeedback(.success, trigger: appeared)
        .symbolEffect(.bounce, value: appeared)
        .onAppear { appeared = true }
        .accessibilityHidden(true)
      Text(summaryTitle)
        .font(DesignTokens.font(.largeTitle))
        .foregroundStyle(DesignTokens.color(.ink1, scheme: colorScheme))
        .accessibilityAddTraits(.isHeader)
        .accessibilityIdentifier("finish-title")
      statTiles(stats)
    }
  }

  @ViewBuilder
  private func statTiles(_ stats: SummaryStats) -> some View {
    if typeSize.isAccessibilitySize {
      VStack(spacing: DesignTokens.Spacing.sm) {
        ForEach(stats.tiles, id: \.label) { tile in
          SyntaxStatStrip(tiles: [tile])
        }
      }
      .accessibilityElement(children: .combine)
      .accessibilityLabel(stats.line)
      .accessibilityIdentifier("finish-duration")
    } else {
      VStack(spacing: DesignTokens.Spacing.sm) {
        SyntaxStatStrip(tiles: Array(stats.tiles.prefix(3)))
        if stats.tiles.count > 3 {
          SyntaxStatStrip(tiles: Array(stats.tiles.dropFirst(3)))
        }
      }
      .accessibilityElement(children: .combine)
      .accessibilityLabel(stats.line)
      .accessibilityIdentifier("finish-duration")
    }
  }

  private var summaryTitle: String {
    let name = workoutName.trimmingCharacters(in: .whitespacesAndNewlines)
    return name.isEmpty ? String(localized: "Workout saved") : name
  }

  private var workoutName: String {
    if !title.isEmpty { return title }
    return (finishModel ?? WorkoutFinishModel.current)?.title ?? ""
  }

  @ViewBuilder
  private var records: some View {
    let records = recordLines
    if !records.isEmpty {
      VStack(alignment: .leading, spacing: DesignTokens.Spacing.sm) {
        SyntaxSectionLabel(String(localized: "PRs"))
        ForEach(records, id: \.self) { record in
          Text(record)
            .foregroundStyle(DesignTokens.color(.green, scheme: colorScheme))
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .syntaxCard()
    }
  }

  private var recordLines: [String] {
    SummaryRecords.lines(exercises: exercises, priorBests: priorBests, unit: unit)
  }

  private func shareButton(_ stats: SummaryStats) -> some View {
    Button {
      shareImage = WorkoutShareCardRenderer.image(shareContent(stats), scheme: colorScheme)
        .map(ShareImageItem.init(image:))
    } label: {
      Label("Share", systemImage: "square.and.arrow.up")
    }
    .buttonStyle(.syntaxSecondary(fullWidth: true))
    .accessibilityHint("Shares an image of this workout")
    .accessibilityIdentifier("summary-share-card")
  }

  private func shareContent(_ stats: SummaryStats) -> WorkoutShareCardContent {
    let day = finishModel?.savedWorkout?.headingDate
    let date = day.flatMap {
      MuscleRecency.date(fromHeading: $0, calendar: HistoryStatsDates.calendar)
    }
    return WorkoutShareCardContent.make(
      title: workoutName, stats: stats, records: recordLines, date: date)
  }

  private func exerciseLines(_ lines: [SummaryStats.ExerciseLine]) -> some View {
    VStack(alignment: .leading, spacing: DesignTokens.Spacing.sm) {
      ForEach(lines, id: \.index) { line in
        HStack(alignment: .center, spacing: DesignTokens.Spacing.md) {
          ExerciseThumbnail(name: line.name, size: 36)
            .accessibilityHidden(true)
          VStack(alignment: .leading, spacing: 2) {
            Text(ExerciseCatalog.localizedTitle(for: line.name))
              .font(DesignTokens.font(.cardTitle))
              .foregroundStyle(DesignTokens.color(.ink1, scheme: colorScheme))
            if !line.sets.isEmpty {
              Text(line.sets)
                .font(DesignTokens.font(.body).monospacedDigit())
                .foregroundStyle(DesignTokens.color(.ink2, scheme: colorScheme))
                .fixedSize(horizontal: false, vertical: true)
            }
          }
          .frame(maxWidth: .infinity, alignment: .leading)
        }
        .syntaxCard(padding: DesignTokens.Spacing.md)
        .accessibilityElement(children: .combine)
      }
    }
  }

}
