import Foundation

/// The training plan in `<vault>/schedule.md` and `<vault>/goals.md`, keyed by `YYYY-MM-DD`.
struct VaultPlanning: Equatable, Sendable {
  var schedule: [ScheduleEntryRecord] = []
  var goals: [GoalRecord] = []

  static let schedulePath = "schedule.md"
  static let goalsPath = "goals.md"

  init(schedule: [ScheduleEntryRecord] = [], goals: [GoalRecord] = []) {
    self.schedule = schedule
    self.goals = goals
  }

  /// An absent file is an empty string, so it reads as an empty list.
  init(scheduleMarkdown: String, goalsMarkdown: String) {
    schedule = readSchedule(markdown: scheduleMarkdown).entries
    goals = readGoals(markdown: goalsMarkdown).goals
  }

  var isEmpty: Bool { schedule.isEmpty && goals.isEmpty }

  var activeGoals: [GoalRecord] { goals.filter { $0.status == .active } }

  func goal(id: String?) -> GoalRecord? {
    guard let id, !id.isEmpty else { return nil }
    return goals.first { $0.id == id }
  }

  func planned(on day: String) -> [ScheduleEntryRecord] {
    schedule.filter { $0.date == day && $0.status == .planned }
  }

  func goalsDue(on day: String) -> [GoalRecord] {
    activeGoals.filter { $0.targetDate == day }
  }

  /// Planned sessions and active goal deadlines by day.
  var days: [String: PlanningDay] {
    var result: [String: PlanningDay] = [:]
    for entry in schedule where entry.status == .planned {
      result[entry.date, default: PlanningDay()].planned.append(entry)
    }
    for goal in activeGoals {
      guard let day = goal.targetDate else { continue }
      result[day, default: PlanningDay()].goals.append(goal)
    }
    return result
  }

  /// The latest day with a planned session or goal deadline.
  var latestDay: String? { days.keys.max() }
}

struct PlanningDay: Equatable, Hashable, Sendable {
  var planned: [ScheduleEntryRecord] = []
  var goals: [GoalRecord] = []

  var isEmpty: Bool { planned.isEmpty && goals.isEmpty }
}

/// A `schedule.md` entry ready to start, with its routine resolved.
struct ScheduledSession: Equatable, Hashable, Sendable {
  var date: String
  var title: String
  var goalTitle: String?
  var routine: String?
  var note: String?
  var exercises: [NextWorkoutExercise]
  var revision: String? = nil

  /// The same shape as `next.md`, so Up Next can show either.
  var file: NextWorkoutFile {
    NextWorkoutFile(title: title, note: note, scheduled: date, exercises: exercises)
  }
}

enum PlanningDates {
  static func dayKey(_ date: Date, calendar: Calendar = HistoryStatsDates.calendar) -> String {
    VaultDayKey.format(date, calendar: calendar)
  }

  /// Only a real `YYYY-MM-DD` day; `2026-02-30` does not roll over into March.
  static func date(_ key: String, calendar: Calendar = HistoryStatsDates.calendar) -> Date? {
    let key = key.trimmingCharacters(in: .whitespaces)
    guard let date = VaultDayKey.parse(key, calendar: calendar, strict: true),
      dayKey(date, calendar: calendar) == key
    else { return nil }
    return date
  }
}
