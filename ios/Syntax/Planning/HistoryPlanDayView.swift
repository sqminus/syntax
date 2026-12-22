import SwiftUI

struct HistoryPlanDayRoute: Hashable {
  let day: String
  let title: String
  let fileNames: [String]
  let plan: PlanningDay
  let goals: [GoalRecord]
  let session: Int

  init(day: HistoryCalendarDay, goals: [GoalRecord], session: Int) {
    self.day = day.id
    title = day.date?.formatted(date: .abbreviated, time: .omitted) ?? day.id
    fileNames = day.fileNames
    plan = day.plan
    self.goals = goals
    self.session = session
  }
}

/// One calendar day: logged workouts, planned `schedule.md` sessions, and `goals.md` deadlines.
struct HistoryPlanDayView: View {
  let route: HistoryPlanDayRoute

  @Environment(\.historyWorkoutActions) private var actions
  @Environment(\.workoutVault) private var vault
  @PaletteScheme private var colorScheme
  @State private var sessions: [ScheduledSession] = []

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: DesignTokens.Spacing.lg) {
        if !visibleFiles.isEmpty { workouts }
        ForEach(sessions, id: \.date) { session in
          PlannedSessionCard(session: session, start: start)
        }
        ForEach(route.plan.goals, id: \.id) { goal in
          GoalSummaryRow(goal: goal).syntaxCard()
        }
      }
      .tabContentColumn()
      .padding(.vertical, DesignTokens.Spacing.lg)
    }
    .syntaxScreenBackground(colorScheme)
    .navigationTitle(route.title)
    .navigationBarTitleDisplayMode(.inline)
    .task(id: route) { await resolveSessions() }
    .accessibilityIdentifier("history-plan-day")
  }

  private var visibleFiles: [String] {
    route.fileNames.filter { actions?.workout($0) != nil }
  }

  private var start: ((ScheduledSession) -> Void)? {
    guard let startScheduled = actions?.startScheduled else { return nil }
    return { startScheduled($0) }
  }

  private var workouts: some View {
    VStack(alignment: .leading, spacing: DesignTokens.Spacing.sm) {
      SyntaxSectionLabel(PlanningCopy.completed)
      ForEach(visibleFiles, id: \.self) { file in
        NavigationLink(value: HistoryWorkoutRoute(fileName: file, session: route.session)) {
          HStack {
            Text(actions?.workout(file)?.title ?? file)
              .font(DesignTokens.font(.cardTitle))
              .foregroundStyle(DesignTokens.color(.ink1, scheme: colorScheme))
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
      }
    }
    .syntaxCard()
  }

  private func resolveSessions() async {
    let fallback = route.plan.planned.map { entry in
      ScheduledSession(
        date: entry.date, title: entry.title,
        goalTitle: route.goals.first { $0.id == entry.goal }?.title ?? entry.goal,
        routine: entry.routine, note: entry.note,
        exercises: entry.exercises.map { NextWorkoutExercise(name: $0.name, target: $0.target) },
        revision: try? entry.revision())
    }
    sessions = fallback
    guard let vault else { return }
    var resolved: [ScheduledSession] = []
    for entry in route.plan.planned {
      resolved.append(await PlanningVault(vault: vault).session(for: entry, goals: route.goals))
    }
    sessions = resolved
  }
}

enum PlanningCopy {
  static let completed = "Completed"
  static let planned = "Planned"
  static let goal = "Goal"
  static let goals = "Goals"
  static let startWorkout = "Start workout"
  static let previewLimit = 6

  static func targetLine(_ goal: GoalRecord) -> String? {
    let parts = [
      goal.current.map { "Now \($0)" }, goal.target.map { "Target \($0)" },
    ].compactMap { $0 }
    return parts.isEmpty ? nil : parts.joined(separator: " → ")
  }

  static func dueLine(_ goal: GoalRecord) -> String? {
    guard let day = goal.targetDate else { return nil }
    guard let date = PlanningDates.date(day) else { return "Due \(day)" }
    return "Due \(date.formatted(date: .abbreviated, time: .omitted))"
  }
}
