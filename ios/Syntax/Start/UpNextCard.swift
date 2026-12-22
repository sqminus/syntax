import SwiftUI

struct UpNextCard: View {
  let file: NextWorkoutFile
  var goalTitle: String?
  let start: () -> Void
  /// Nil for a `schedule.md` day: Clear only removes `next.md`.
  let clear: (() -> Void)?
  var onRoutineSaved: (String) -> Void = { _ in }

  @PaletteScheme private var colorScheme
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var expanded = false
  @State private var confirmsClear = false
  @State private var asksForRoutineName = false

  var body: some View {
    VStack(alignment: .leading, spacing: DesignTokens.Spacing.md) {
      header
      exerciseList
      HStack(spacing: DesignTokens.Spacing.md) {
        Button(action: start) {
          Label(UpNextCopy.start, systemImage: "play.fill")
        }
        .buttonStyle(.syntaxPrimary(fullWidth: true))
        .accessibilityIdentifier("train-up-next-start")
        if clear != nil {
          Button(UpNextCopy.clear) { confirmsClear = true }
            .buttonStyle(.plain)
            .font(DesignTokens.font(.label))
            .foregroundStyle(DesignTokens.color(.ink2, scheme: colorScheme))
            .padding(.horizontal, DesignTokens.Spacing.sm)
            .frame(minHeight: UpNextCopy.minTapHeight)
            .contentShape(Rectangle())
            .accessibilityIdentifier("train-up-next-clear")
        }
      }
    }
    .syntaxCard(padding: DesignTokens.Spacing.lg)
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier("train-up-next")
    .modifier(
      RoutineSavePrompt(
        exercises: file.exercises, defaultName: file.displayTitle,
        isPresented: $asksForRoutineName, reportsSuccess: true, onSaved: onRoutineSaved)
    )
    .confirmationDialog(
      UpNextCopy.clearTitle, isPresented: $confirmsClear, titleVisibility: .visible
    ) {
      Button(UpNextCopy.clearConfirm, role: .destructive) { clear?() }
      Button("Cancel", role: .cancel) {}
    }
  }

  private var header: some View {
    VStack(alignment: .leading, spacing: DesignTokens.Spacing.xs) {
      HStack {
        SyntaxSectionLabel(UpNextCopy.label)
        Spacer()
        routineMenu
      }
      Text(file.displayTitle)
        .font(DesignTokens.font(.cardTitle))
        .foregroundStyle(DesignTokens.color(.ink1, scheme: colorScheme))
        .lineLimit(UpNextCopy.titleLines)
      if let goalTitle {
        GoalBadge(title: goalTitle)
          .accessibilityIdentifier("train-up-next-goal")
      }
      ForEach(UpNextCopy.details(file), id: \.self) { detail in
        Text(detail)
          .font(DesignTokens.font(.label).weight(.regular))
          .foregroundStyle(DesignTokens.color(.ink2, scheme: colorScheme))
          .fixedSize(horizontal: false, vertical: true)
      }
    }
  }

  private var routineMenu: some View {
    Menu {
      Button(RoutineSaveCopy.title, systemImage: "square.and.arrow.down") {
        ModalHandoff.afterMenu { asksForRoutineName = true }
      }
      .disabled(file.exercises.isEmpty)
      .accessibilityIdentifier("train-up-next-save-routine")
    } label: {
      Image(systemName: "ellipsis")
        .font(DesignTokens.font(.body))
        .foregroundStyle(DesignTokens.color(.ink2, scheme: colorScheme))
        .frame(minWidth: 44, minHeight: 44)
        .contentShape(Rectangle())
    }
    .accessibilityLabel("Up Next actions")
    .accessibilityIdentifier("train-up-next-menu")
  }

  private var exerciseList: some View {
    let shown = expanded ? file.exercises : UpNextCopy.preview(file)
    return VStack(alignment: .leading, spacing: DesignTokens.Spacing.xs) {
      ForEach(Array(shown.enumerated()), id: \.offset) { _, row in
        HStack(alignment: .firstTextBaseline, spacing: DesignTokens.Spacing.sm) {
          Text(ExerciseCatalog.localizedTitle(for: row.name))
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
      if let more = UpNextCopy.more(file) {
        Button {
          withAnimation(reduceMotion ? nil : .snappy(duration: 0.25)) { expanded.toggle() }
        } label: {
          Text(expanded ? UpNextCopy.showLess : more)
            .font(DesignTokens.font(.caption))
            .foregroundStyle(DesignTokens.color(.ink2, scheme: colorScheme))
            .frame(minHeight: 32, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("train-up-next-expand")
      }
    }
  }
}

enum UpNextCopy {
  static let label = String(localized: "Up Next")
  static let start = String(localized: "Start")
  static let clear = String(localized: "Clear")
  static let showLess = String(localized: "Show less")
  static let clearTitle = String(localized: "Clear Up Next?")
  static let clearConfirm = String(localized: "Clear plan")
  static let previewLimit = 5
  static let titleLines = 2
  static let minTapHeight: CGFloat = 44

  static func details(
    _ file: NextWorkoutFile, today: Date = .now, calendar: Calendar = HistoryStatsDates.calendar
  ) -> [String] {
    let scheduled = file.scheduled.map { scheduledLabel($0, today: today, calendar: calendar) }
    return [scheduled, file.note].compactMap { $0 }
  }

  static func scheduledLabel(
    _ raw: String, today: Date = .now, calendar: Calendar = HistoryStatsDates.calendar
  ) -> String {
    guard let date = PlanningDates.date(raw, calendar: calendar) else { return raw }
    let startToday = calendar.startOfDay(for: today)
    let startDate = calendar.startOfDay(for: date)
    guard let delta = calendar.dateComponents([.day], from: startToday, to: startDate).day else {
      return raw
    }
    switch delta {
    case 0: return String(localized: String(localized: "Today"))
    case 1: return String(localized: String(localized: "Tomorrow"))
    case -1: return String(localized: String(localized: "Yesterday"))
    case ..<(-1): return "\(-delta)d overdue"
    default: return raw
    }
  }

  static func preview(_ file: NextWorkoutFile) -> [NextWorkoutExercise] {
    Array(file.exercises.prefix(previewLimit))
  }

  static func more(_ file: NextWorkoutFile) -> String? {
    let hidden = file.exercises.count - previewLimit
    guard hidden > 0 else { return nil }
    return "+\(hidden) more"
  }
}

/// Reloads `next.md` when Train appears, the vault changes, a workout ends, or
/// the app returns from Shortcuts.
struct UpNextLoader: ViewModifier {
  let store: UpNextStore
  let vaultURL: URL?
  let revision: Int

  @Environment(\.workoutVault) private var workoutVault
  @Environment(\.scenePhase) private var scenePhase

  func body(content: Content) -> some View {
    content
      .task(id: UpNextLoadKey(vaultURL: vaultURL, revision: revision)) {
        await store.reload(vault: vaultURL == nil ? nil : workoutVault)
      }
      .onChange(of: scenePhase) { _, phase in
        guard phase == .active, vaultURL != nil else { return }
        Task { await store.reload(vault: workoutVault) }
      }
  }
}

private struct UpNextLoadKey: Equatable {
  var vaultURL: URL?
  var revision: Int
}
