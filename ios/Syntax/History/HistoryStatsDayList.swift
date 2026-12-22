import SwiftUI

struct HistoryCalendarRoute: Hashable {
  let fileNames: [String]
  let title: String
  let session: Int
}

/// The workouts logged on one calendar day, with the same actions as the Workouts list.
struct HistoryStatsDayList: View {
  let fileNames: [String]
  let title: String
  let session: Int

  @Environment(\.historyWorkoutActions) private var actions
  @Environment(\.dismiss) private var dismiss
  @PaletteScheme private var colorScheme
  @State private var pendingDelete: String?
  @State private var routineRequest: HistoryRoutineRequest?
  @State private var editRequest: HistoryEditRequest?

  private var visibleFiles: [String] {
    fileNames.filter { actions?.workout($0) != nil }
  }

  var body: some View {
    ScrollView {
      LazyVStack(alignment: .leading, spacing: 12) {
        ForEach(visibleFiles, id: \.self) { file in
          link(file)
        }
      }
      .tabContentColumn()
      .padding(.vertical, DesignTokens.Spacing.lg)
    }
    .syntaxScreenBackground(colorScheme)
    .navigationTitle(title)
    .navigationBarTitleDisplayMode(.inline)
    .historyDeleteFlow(pending: $pendingDelete)
    .historyRoutineFlow(request: $routineRequest)
    .historyEditFlow(request: $editRequest)
    .onChange(of: visibleFiles) { _, files in
      if files.isEmpty { dismiss() }
    }
  }

  @ViewBuilder
  private func link(_ file: String) -> some View {
    if let workout = actions?.workout(file) {
      let title = workout.title
      NavigationLink(value: HistoryWorkoutRoute(fileName: file, session: session)) {
        HStack {
          VStack(alignment: .leading, spacing: 2) {
            Text(title)
              .font(DesignTokens.font(.cardTitle))
              .foregroundStyle(DesignTokens.color(.ink1, scheme: colorScheme))
            let subtitle = workoutSubtitle(workout)
            if !subtitle.isEmpty {
              Text(subtitle)
                .font(DesignTokens.font(.caption).monospacedDigit())
                .foregroundStyle(DesignTokens.color(.ink2, scheme: colorScheme))
            }
          }
          Spacer()
          Image(systemName: "chevron.right")
            .font(DesignTokens.font(.caption))
            .foregroundStyle(DesignTokens.color(.ink3, scheme: colorScheme))
        }
        .frame(minHeight: 44)
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityIdentifier("history-calendar-workout-\(file)")
      .historyWorkoutRowActions(
        fileName: file, title: title, pendingDelete: $pendingDelete,
        routineRequest: $routineRequest, editRequest: $editRequest)
    }
  }

  private func workoutSubtitle(_ workout: HistoryWorkout) -> String {
    guard case .parsed(let doc) = workout.document else { return "" }
    let sets = doc.exercises.reduce(0) { $0 + $1.sets.filter { !$0.warmup }.count }
    let parts = [
      HistoryListCopy.count(doc.exercises.count, one: "exercise", many: "exercises"),
      HistoryListCopy.count(sets, one: "set", many: "sets"),
    ]
    return parts.joined(separator: " · ")
  }
}
