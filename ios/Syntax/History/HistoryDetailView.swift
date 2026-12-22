import SwiftUI

struct HistoryDetailView: View {
  let detail: HistoryDetail

  @PaletteScheme private var colorScheme
  @AppStorage(AppSettingsKey.units) private var unit = WeightUnit.kilograms
  @State private var sheet: DetailSheet?
  @Environment(\.dismiss) private var dismiss
  @Environment(\.historyDelete) private var deleteAction
  @Environment(\.historyWorkoutActions) private var workoutActions
  @State private var pendingDelete: String?
  @State private var routineRequest: HistoryRoutineRequest?
  @State private var editRequest: HistoryEditRequest?
  @State private var edited: HistoryDetail?
  @State private var expandedExercises: Set<Int> = []

  private enum DetailSheet: Identifiable {
    case share(ShareImageItem)
    case exerciseHistory(HistoryExerciseDetail)

    var id: String {
      switch self {
      case .share(let item): "share-\(item.id)"
      case .exerciseHistory(let exercise): "exercise-\(exercise.id)"
      }
    }
  }

  private var current: HistoryDetail { edited ?? detail }
  private var usesCollapsedExercises: Bool {
    current.exercises.count > 4 || current.exercises.reduce(0) { $0 + $1.sets.count } > 16
  }

  var body: some View {
    ScrollView {
      HStack(alignment: .top, spacing: 0) {
        Spacer(minLength: 0)
        details.frame(maxWidth: 680, alignment: .leading)
        Spacer(minLength: 0)
      }
      .padding(.horizontal, DesignTokens.Spacing.lg)
      .padding(.top, 8)
      .padding(.bottom, 24)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    .background {
      DesignTokens.color(.surface0, scheme: colorScheme).ignoresSafeArea()
    }
    .toolbar(.visible, for: .navigationBar)
    .navigationTitle(current.title)
    .navigationBarTitleDisplayMode(.large)
    .modifier(SnapshotAppearMarker(screen: .historyDetail))
    .toolbar {
      if deleteAction != nil || workoutActions != nil || current.shareExercises != nil {
        ToolbarItem(placement: .topBarTrailing) { actionsMenu }
      }
    }
    .sheet(item: $sheet) { sheetContent($0) }
    .historyDeleteFlow(pending: $pendingDelete) { dismiss() }
    .historyRoutineFlow(request: $routineRequest)
    .historyEditFlow(request: $editRequest) {
      edited = workoutActions?.workout(detail.fileName).map(HistoryDetailModel.make) ?? edited
      expandedExercises.removeAll()
    }
  }

  @ViewBuilder
  private func sheetContent(_ shown: DetailSheet) -> some View {
    switch shown {
    case .share(let item):
      ActivityShareSheet(items: [item.image])
        .presentationDetents([.medium, .large])
    case .exerciseHistory(let exercise):
      HistoryExerciseSessions(
        name: exercise.name,
        entries: workoutActions?.exerciseHistory?(exercise.name, current.fileName) ?? []
      )
      .environment(\.historyWorkoutActions, workoutActions)
      .environment(\.historyDelete, deleteAction)
    }
  }

  private var details: some View {
    VStack(alignment: .leading, spacing: DesignTokens.Spacing.md) {
      if let date = current.date {
        Text(date)
          .font(DesignTokens.font(.label))
          .foregroundStyle(DesignTokens.color(.ink2, scheme: colorScheme))
          .accessibilityIdentifier("history-detail-title")
      }
      if current.isHybrid { badge(HistoryCopy.hybrid) }
      if current.isReadOnly { badge(HistoryCopy.readOnly) }
      if current.isUnreadable {
        Text(HistoryCopy.unreadable)
          .font(DesignTokens.font(.body))
          .foregroundStyle(DesignTokens.color(.ink1, scheme: colorScheme))
          .fixedSize(horizontal: false, vertical: true)
      } else {
        HistoryDetailHeader(summary: current.summary)
      }
      HistoryDetailActionBar(
        fileName: current.fileName, title: current.title, routineRequest: $routineRequest,
        editRequest: $editRequest)
      if let note = current.sessionNote {
        WorkoutNoteCard(note: note)
          .accessibilityIdentifier("history-session-note")
      }
      exercises
    }
  }

  private var actionsMenu: some View {
    Menu {
      if current.shareExercises != nil {
        Button("Share", systemImage: "square.and.arrow.up") { ModalHandoff.afterMenu(share) }
          .accessibilityIdentifier("history-detail-share")
      }
      HistoryWorkoutMenuItems(
        fileName: current.fileName, title: current.title, routineRequest: $routineRequest,
        editRequest: $editRequest, pendingDelete: $pendingDelete)
    } label: {
      Label(HistoryWorkoutCopy.actions, systemImage: "ellipsis")
        .labelStyle(.iconOnly)
    }
    .tint(.primary)
    .accessibilityLabel(HistoryWorkoutCopy.actions)
    .accessibilityIdentifier("history-detail-menu")
  }

  private func share() {
    guard let exercises = current.shareExercises else { return }
    let date = current.date.flatMap {
      MuscleRecency.date(fromHeading: $0, calendar: HistoryStatsDates.calendar)
    }
    let stats = SummaryStats.make(
      exercises: exercises, duration: current.summary.rawDuration, unit: unit)
    let bests = workoutActions?.priorBests?(current.fileName) ?? [:]
    let records = SummaryRecords.lines(exercises: exercises, priorBests: bests, unit: unit)
    let content = WorkoutShareCardContent.make(
      title: current.title, stats: stats, records: records, date: date)
    sheet = WorkoutShareCardRenderer.image(content, scheme: colorScheme)
      .map { .share(ShareImageItem(image: $0)) }
  }

  private var exercises: some View {
    VStack(alignment: .leading, spacing: DesignTokens.Spacing.md) {
      ForEach(current.exercises) { exercise in
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.sm) {
          if usesCollapsedExercises && !exercise.sets.isEmpty {
            compactExercise(exercise)
          } else {
            exerciseHeading(exercise)
            setDetails(exercise)
          }
        }
        .syntaxCard()
      }
    }
  }

  private func compactExercise(_ exercise: HistoryExerciseDetail) -> some View {
    HStack(alignment: .top, spacing: DesignTokens.Spacing.sm) {
      DisclosureGroup(
        isExpanded: Binding(
          get: { expandedExercises.contains(exercise.id) },
          set: { expanded in
            if expanded {
              expandedExercises.insert(exercise.id)
            } else {
              expandedExercises.remove(exercise.id)
            }
          }
        )
      ) {
        setDetails(exercise)
          .padding(.top, DesignTokens.Spacing.sm)
      } label: {
        HStack(spacing: DesignTokens.Spacing.md) {
          ExerciseThumbnail(name: exercise.name, size: 40)
          VStack(alignment: .leading, spacing: 2) {
            Text(ExerciseCatalog.localizedTitle(for: exercise.name)).font(DesignTokens.font(.cardTitle))
            Text(
              [exercise.summary.countLabel, exercise.summary.bestSet].compactMap { $0 }
                .joined(separator: " · ")
            )
            .font(DesignTokens.font(.caption))
            .foregroundStyle(DesignTokens.color(.ink2, scheme: colorScheme))
          }
        }
        .foregroundStyle(DesignTokens.color(.ink1, scheme: colorScheme))
      }
      .disclosureGroupStyle(
        WorkoutReviewDisclosureStyle(id: "history-exercise-sets-\(exercise.id)"))
      if workoutActions?.exerciseHistory != nil {
        Button {
          sheet = .exerciseHistory(exercise)
        } label: {
          Image(systemName: "clock.arrow.circlepath")
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(DesignTokens.color(.ink2, scheme: colorScheme))
        .accessibilityLabel("Session history for \(exercise.name)")
        .accessibilityIdentifier("history-exercise-\(exercise.id)")
      }
    }
  }

  private func setDetails(_ exercise: HistoryExerciseDetail) -> some View {
    VStack(alignment: .leading, spacing: DesignTokens.Spacing.sm) {
      ForEach(Array(exercise.sets.enumerated()), id: \.offset) { index, set in
        setBody(set, exercise: exercise, setIndex: index)
      }
    }
  }

  private func exerciseHeading(_ exercise: HistoryExerciseDetail) -> some View {
    Button {
      sheet = .exerciseHistory(exercise)
    } label: {
      HStack(spacing: DesignTokens.Spacing.md) {
        ExerciseThumbnail(name: exercise.name, size: 40)
        Text(ExerciseCatalog.localizedTitle(for: exercise.name))
          .font(DesignTokens.font(.cardTitle))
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
    .disabled(workoutActions?.exerciseHistory == nil)
    .accessibilityAddTraits(.isHeader)
    .accessibilityHint("Shows recent sets")
    .accessibilityIdentifier("history-exercise-\(exercise.id)")
  }

  @ViewBuilder
  private func setBody(
    _ set: HistorySetDetail,
    exercise: HistoryExerciseDetail,
    setIndex: Int
  ) -> some View {
    switch set {
    case .line(let text):
      Text(text)
        .font(DesignTokens.font(.numeric))
        .foregroundStyle(DesignTokens.color(.ink2, scheme: colorScheme))
        .frame(maxWidth: .infinity, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
    case .segment(let distance, let time, let pace, let load):
      segmentBlock(
        HistorySegment(
          name: exercise.name,
          distance: distance,
          time: time,
          pace: pace,
          load: load
        ),
        index: segmentIndex(exerciseID: exercise.id, setIndex: setIndex)
      )
    }
  }

  private func segmentBlock(_ segment: HistorySegment, index: Int) -> some View {
    let metrics = [segment.distance, segment.time, segment.pace, segment.load].compactMap { $0 }
    return Text(metrics.joined(separator: " · "))
      .font(DesignTokens.font(.body).monospaced())
      .foregroundStyle(DesignTokens.color(.ink2, scheme: colorScheme))
      .frame(maxWidth: .infinity, alignment: .leading)
      .fixedSize(horizontal: false, vertical: true)
      .accessibilityIdentifier("history-segment-\(index)")
      .accessibilityLabel(segmentLabel(segment))
  }

  private func badge(_ text: String) -> some View {
    Text(text)
      .font(DesignTokens.font(.label))
      .foregroundStyle(DesignTokens.color(.ink1, scheme: colorScheme))
      .padding(.horizontal, 10)
      .padding(.vertical, 4)
      .background {
        Capsule().fill(DesignTokens.color(.surface2, scheme: colorScheme))
      }
  }

  private func segmentLabel(_ segment: HistorySegment) -> String {
    [segment.name, segment.distance, segment.time, segment.pace, segment.load]
      .compactMap { $0 }.joined(separator: ", ")
  }

  private func segmentIndex(exerciseID: Int, setIndex: Int) -> Int {
    var count = 0
    for exercise in current.exercises {
      for (index, set) in exercise.sets.enumerated() {
        if exercise.id == exerciseID, index == setIndex {
          return count
        }
        if case .segment = set {
          count += 1
        }
      }
    }
    return count
  }
}
