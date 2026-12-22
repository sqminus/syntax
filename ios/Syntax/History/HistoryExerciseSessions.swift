import SwiftUI

struct HistoryExerciseSessions: View {
  let name: String
  let entries: [LibrarySessionEntry]

  @Environment(\.dismiss) private var dismiss
  @Environment(\.historyWorkoutActions) private var actions
  @PaletteScheme private var colorScheme

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.md) {
          if let actions {
            NavigationLink(value: ExerciseProgressionRoute(name: name, session: actions.sessionID))
            {
              Text("Session dates ›")
                .font(DesignTokens.font(.body).weight(.semibold))
                .foregroundStyle(DesignTokens.color(.accent, scheme: colorScheme))
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
          }
          if entries.isEmpty {
            Text("No sets logged for this exercise.")
              .foregroundStyle(DesignTokens.color(.ink2, scheme: colorScheme))
          } else {
            LibrarySessionHistoryCard(entries: entries)
          }
        }
        .frame(maxWidth: 680, alignment: .leading)
        .frame(maxWidth: .infinity)
        .padding(DesignTokens.Spacing.lg)
      }
      .syntaxScreenBackground(colorScheme)
      .navigationTitle(name)
      .navigationBarTitleDisplayMode(.inline)
      .navigationDestination(for: ExerciseProgressionRoute.self) { route in
        if let actions, route.session == actions.sessionID {
          ExerciseProgressionView(
            name: route.name, points: actions.progression(route.name), session: route.session)
        }
      }
      .modifier(HistoryProgressionWorkoutNavigation())
      .toolbar {
        ToolbarItem(placement: .topBarTrailing) { Button("Done") { dismiss() } }
      }
    }
  }
}

struct HistoryProgressionWorkoutNavigation: ViewModifier {
  @Environment(\.historyWorkoutActions) private var actions
  @Environment(\.historyDelete) private var delete

  func body(content: Content) -> some View {
    content.navigationDestination(for: HistoryWorkoutRoute.self) { route in
      if let actions, actions.sessionID == route.session,
        let workout = actions.workout(route.fileName)
      {
        LibraryWorkoutDestination(workout: workout, actions: actions, delete: delete)
      }
    }
  }
}
