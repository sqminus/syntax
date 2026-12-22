import SwiftUI

/// Monday-first week around today, marking days that have a workout heading.
struct WeeklyActivity: Equatable {
  struct Day: Equatable, Identifiable {
    var dayKey: String = ""
    var initial: String
    var name: String
    var number: Int
    var trained: Bool
    var isToday: Bool

    var id: String { name }
  }

  /// Month and year of today, as "NOV 2026".
  var month: String
  /// Today's full date for VoiceOver, as "Sunday, Nov 29".
  var dateLabel: String
  var days: [Day]

  var count: Int { days.filter(\.trained).count }

  static func week(
    today: Date, headings: [String?], calendar base: Calendar = HistoryStatsDates.calendar
  ) -> WeeklyActivity {
    let trained = Set(
      headings.compactMap { heading in
        heading.flatMap { MuscleRecency.date(fromHeading: $0, calendar: base) }
          .map { VaultDayKey.format($0, calendar: base) }
      })
    return week(today: today, calendar: base) { trained.contains($0) }
  }

  static func week(
    today: Date, calendar base: Calendar = HistoryStatsDates.calendar, hasWorkout: (String) -> Bool
  ) -> WeeklyActivity {
    var calendar = base
    calendar.firstWeekday = 2
    let start = calendar.dateInterval(of: .weekOfYear, for: today)?.start ?? today
    let days = (0..<7).compactMap { offset -> Day? in
      guard let day = calendar.date(byAdding: .day, value: offset, to: start) else { return nil }
      let name = day.formatted(style(calendar).weekday(.wide))
      let key = VaultDayKey.format(day, calendar: calendar)
      return Day(
        dayKey: key,
        initial: String(name.prefix(1)), name: name,
        number: calendar.component(.day, from: day),
        trained: hasWorkout(key),
        isToday: calendar.isDate(day, inSameDayAs: today))
    }
    let month = today.formatted(style(calendar).month(.abbreviated).year())
    let dateLabel = today.formatted(style(calendar).weekday(.wide).month(.abbreviated).day())
    return WeeklyActivity(month: month.uppercased(), dateLabel: dateLabel, days: days)
  }

  private static func style(_ calendar: Calendar) -> Date.FormatStyle {
    Date.FormatStyle(
      date: .omitted, time: .omitted, locale: Locale(identifier: "en_US_POSIX"),
      calendar: calendar, timeZone: calendar.timeZone)
  }
}

struct WeeklyActivityStrip: View {
  let activity: WeeklyActivity
  var onSelectDay: ((WeeklyActivity.Day) -> Void)? = nil
  var onOpenStats: (() -> Void)? = nil

  @PaletteScheme private var colorScheme

  var body: some View {
    VStack(alignment: .leading, spacing: DesignTokens.Spacing.md) {
      headerRow
      HStack(spacing: 0) {
        ForEach(activity.days) { day in
          dayCell(day)
            .frame(maxWidth: .infinity)
        }
      }
    }
    .syntaxCard()
    .accessibilityElement(children: .contain)
    .accessibilityLabel(accessibilityText)
    .accessibilityIdentifier("train-weekly-activity")
  }

  @ViewBuilder
  private var headerRow: some View {
    let content = HStack(alignment: .firstTextBaseline) {
      Text(activity.month)
        .font(DesignTokens.font(.sectionLabel))
        .tracking(DesignTokens.labelTracking)
        .foregroundStyle(color(.ink2))
      Spacer(minLength: DesignTokens.Spacing.sm)
      HStack(spacing: DesignTokens.Spacing.xs) {
        Text("\(activity.count)/wk")
          .font(DesignTokens.font(.label).monospacedDigit())
          .foregroundStyle(color(.ink1))
        if onOpenStats != nil {
          Image(systemName: "chevron.right")
            .font(DesignTokens.font(.caption))
            .foregroundStyle(color(.ink3))
            .accessibilityHidden(true)
        }
      }
    }
    .contentShape(Rectangle())

    if let onOpenStats {
      Button(action: onOpenStats) { content }
        .buttonStyle(.plain)
        .accessibilityLabel("\(accessibilityText). Open History")
        .accessibilityIdentifier("train-weekly-stats")
    } else {
      content
    }
  }

  @ViewBuilder
  private func dayCell(_ day: WeeklyActivity.Day) -> some View {
    if day.trained, let onSelectDay {
      Button {
        onSelectDay(day)
      } label: {
        dayColumn(day)
          .frame(minHeight: 44)
          .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityLabel("\(day.name) \(day.number), trained. View workout")
      .accessibilityIdentifier("train-weekly-day-\(day.dayKey)")
    } else {
      dayColumn(day)
        .frame(minHeight: 44)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(day.name) \(day.number)")
    }
  }

  private func dayColumn(_ day: WeeklyActivity.Day) -> some View {
    VStack(spacing: 6) {
      Text(day.initial)
        .font(DesignTokens.font(.columnHeader))
        .foregroundStyle(color(day.isToday ? .ink1 : .ink3))
      Text("\(day.number)")
        .font(.subheadline.weight(day.isToday ? .bold : .regular).monospacedDigit())
        .foregroundStyle(color(day.isToday ? .onAccent : .ink1))
        .frame(width: 28, height: 28)
        .background {
          if day.isToday {
            RoundedRectangle(cornerRadius: 8, style: .continuous).fill(color(.accent))
          }
        }
      Circle()
        .fill(color(.green))
        .frame(width: 4, height: 4)
        .opacity(day.trained ? 1 : 0)
    }
  }

  private var accessibilityText: String {
    let trained = activity.days.filter(\.trained).map(\.name)
    let days = HistoryListCopy.count(activity.count, one: "training day", many: "training days")
    guard !trained.isEmpty else { return "\(activity.dateLabel). \(days) this week" }
    return "\(activity.dateLabel). \(days) this week: \(trained.joined(separator: ", "))"
  }

  private func color(_ name: DesignTokens.ColorName) -> Color {
    DesignTokens.color(name, scheme: colorScheme)
  }
}

struct TrainDayWorkoutsPresenter: ViewModifier {
  @Binding var day: WeeklyActivity.Day?
  let workouts: (String) -> [HistoryWorkout]
  let repeatWorkout: (RepeatLastPlan) -> Void

  @Environment(\.historyWorkoutActions) private var actions
  @Environment(\.historyDelete) private var delete
  @State private var pendingRepeat: RepeatLastPlan?

  func body(content: Content) -> some View {
    content.sheet(item: $day, onDismiss: startRepeat) { day in
      TrainDayWorkoutsSheet(
        dayTitle: "\(day.name), \(day.number)", workouts: workouts(day.dayKey)
      )
      .environment(\.historyWorkoutActions, dayActions)
      .environment(\.historyDelete, delete)
    }
  }

  private var dayActions: HistoryWorkoutActions? {
    guard var actions else { return nil }
    actions.repeatWorkout = { plan in
      pendingRepeat = plan
      day = nil
    }
    return actions
  }

  private func startRepeat() {
    guard let pendingRepeat else { return }
    self.pendingRepeat = nil
    repeatWorkout(pendingRepeat)
  }
}

/// Shows the workout(s) logged on a day tapped in `WeeklyActivityStrip`.
struct TrainDayWorkoutsSheet: View {
  let dayTitle: String
  let workouts: [HistoryWorkout]

  @PaletteScheme private var colorScheme
  @Environment(\.dismiss) private var dismiss
  @Environment(\.historyWorkoutActions) private var actions
  @Environment(\.historyDelete) private var delete

  var body: some View {
    NavigationStack {
      Group {
        if workouts.count == 1, let workout = workouts.first {
          detail(workout)
        } else {
          listContent
        }
      }
      .toolbar {
        ToolbarItem(placement: .topBarTrailing) {
          Button("Done") { dismiss() }
            .font(DesignTokens.font(.label))
            .foregroundStyle(DesignTokens.color(.ink1, scheme: colorScheme))
        }
      }
    }
    .presentationDetents([.large])
  }

  private func detail(_ workout: HistoryWorkout) -> some View {
    HistoryDetailView(detail: HistoryDetailModel.make(workout))
      .environment(\.historyWorkoutActions, actions)
      .environment(\.historyDelete, delete)
  }

  private var listContent: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: DesignTokens.Spacing.md) {
        ForEach(workouts, id: \.fileName) { workout in
          NavigationLink {
            detail(workout)
          } label: {
            HStack {
              Text(workout.title)
                .font(DesignTokens.font(.cardTitle))
                .foregroundStyle(DesignTokens.color(.ink1, scheme: colorScheme))
              Spacer()
              Image(systemName: "chevron.right")
                .font(DesignTokens.font(.caption))
                .foregroundStyle(DesignTokens.color(.ink3, scheme: colorScheme))
            }
            .frame(minHeight: 44)
            .syntaxCard(padding: DesignTokens.Spacing.md)
          }
          .buttonStyle(.plain)
        }
      }
      .padding(DesignTokens.Spacing.lg)
    }
    .syntaxScreenBackground(colorScheme)
    .navigationTitle(dayTitle)
    .navigationBarTitleDisplayMode(.inline)
  }
}
