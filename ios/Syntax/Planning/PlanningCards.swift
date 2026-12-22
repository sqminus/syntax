import SwiftUI

/// A planned `schedule.md` session with its exercises and a start action.
struct PlannedSessionCard: View {
  let session: ScheduledSession
  let start: ((ScheduledSession) -> Void)?

  @PaletteScheme private var colorScheme

  var body: some View {
    VStack(alignment: .leading, spacing: DesignTokens.Spacing.sm) {
      SyntaxSectionLabel(PlanningCopy.planned)
      Text(session.title.isEmpty ? NextWorkoutFile.defaultTitle : session.title)
        .font(DesignTokens.font(.cardTitle))
        .foregroundStyle(DesignTokens.color(.ink1, scheme: colorScheme))
      if let goal = session.goalTitle {
        GoalBadge(title: goal)
      }
      ForEach(details, id: \.self) { line in
        Text(line)
          .font(DesignTokens.font(.caption))
          .foregroundStyle(DesignTokens.color(.ink2, scheme: colorScheme))
          .fixedSize(horizontal: false, vertical: true)
      }
      exerciseList
      if let start {
        Button {
          start(session)
        } label: {
          Label(PlanningCopy.startWorkout, systemImage: "play.fill")
        }
        .buttonStyle(.syntaxPrimary(fullWidth: true))
        .disabled(session.exercises.isEmpty)
        .accessibilityIdentifier("history-plan-start-\(session.date)")
      }
    }
    .syntaxCard()
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier("history-plan-session-\(session.date)")
  }

  private var details: [String] {
    [session.routine.map { "Routine: \($0)" }, session.note].compactMap { $0 }
  }

  private var exerciseList: some View {
    let shown = session.exercises.prefix(PlanningCopy.previewLimit)
    let hidden = session.exercises.count - shown.count
    return VStack(alignment: .leading, spacing: DesignTokens.Spacing.xs) {
      ForEach(Array(shown.enumerated()), id: \.offset) { _, row in
        HStack(alignment: .firstTextBaseline, spacing: DesignTokens.Spacing.sm) {
          Text(row.name)
            .font(DesignTokens.font(.body))
            .foregroundStyle(DesignTokens.color(.ink1, scheme: colorScheme))
            .frame(maxWidth: .infinity, alignment: .leading)
          if let target = row.target {
            Text(target)
              .font(DesignTokens.font(.caption).monospacedDigit())
              .foregroundStyle(DesignTokens.color(.ink3, scheme: colorScheme))
          }
        }
      }
      if hidden > 0 {
        Text("+\(hidden) more")
          .font(DesignTokens.font(.caption))
          .foregroundStyle(DesignTokens.color(.ink2, scheme: colorScheme))
      }
    }
  }
}

/// The goal a planned session works toward.
struct GoalBadge: View {
  let title: String

  @PaletteScheme private var colorScheme

  var body: some View {
    HStack(spacing: DesignTokens.Spacing.xs) {
      Image(systemName: "flag.fill")
        .foregroundStyle(DesignTokens.color(.yellow, scheme: colorScheme))
      Text(title)
        .foregroundStyle(DesignTokens.color(.ink1, scheme: colorScheme))
    }
    .font(DesignTokens.font(.caption).weight(.semibold))
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("Goal: \(title)")
  }
}

/// One `goals.md` goal: title, progress toward the target, deadline and note.
struct GoalSummaryRow: View {
  let goal: GoalRecord

  @PaletteScheme private var colorScheme

  var body: some View {
    VStack(alignment: .leading, spacing: DesignTokens.Spacing.xs) {
      HStack(alignment: .firstTextBaseline, spacing: DesignTokens.Spacing.sm) {
        Image(systemName: "flag.fill")
          .font(DesignTokens.font(.caption))
          .foregroundStyle(DesignTokens.color(.yellow, scheme: colorScheme))
          .accessibilityHidden(true)
        Text(goal.title)
          .font(DesignTokens.font(.cardTitle))
          .foregroundStyle(DesignTokens.color(.ink1, scheme: colorScheme))
          .frame(maxWidth: .infinity, alignment: .leading)
        if let due = PlanningCopy.dueLine(goal) {
          Text(due)
            .font(DesignTokens.font(.caption).monospacedDigit())
            .foregroundStyle(DesignTokens.color(.ink2, scheme: colorScheme))
        }
      }
      ForEach([PlanningCopy.targetLine(goal), goal.note].compactMap { $0 }, id: \.self) { line in
        Text(line)
          .font(DesignTokens.font(.caption))
          .foregroundStyle(DesignTokens.color(.ink2, scheme: colorScheme))
          .fixedSize(horizontal: false, vertical: true)
      }
    }
    .accessibilityElement(children: .combine)
    .accessibilityIdentifier("history-goal-\(goal.id)")
  }
}

/// Active goals under the Stats calendar, so goals without a deadline stay visible too.
struct PlanningGoalsCard: View {
  let goals: [GoalRecord]

  @PaletteScheme private var colorScheme

  var body: some View {
    VStack(alignment: .leading, spacing: DesignTokens.Spacing.md) {
      SyntaxSectionLabel(PlanningCopy.goals)
      ForEach(Array(goals.enumerated()), id: \.offset) { index, goal in
        if index > 0 {
          Rectangle()
            .fill(DesignTokens.color(.line, scheme: colorScheme))
            .frame(height: 0.5)
        }
        GoalSummaryRow(goal: goal)
      }
    }
    .syntaxCard(padding: DesignTokens.Spacing.lg)
    .accessibilityIdentifier("history-goals")
  }
}

/// Loads the vault's schedule and goals for the Stats tab.
@MainActor
@Observable
final class PlanningStore {
  private(set) var planning = VaultPlanning()

  func reload(vault: VaultStore?) async {
    guard let vault else {
      planning = VaultPlanning()
      return
    }
    planning = await PlanningVault(vault: vault).load()
  }
}
