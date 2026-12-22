import Foundation

enum MuscleRecency {
  struct ExerciseDay: Equatable {
    var name: String
    var day: Date
  }

  struct Recovery: Equatable {
    var muscle: MuscleGroup
    var percent: Int
    var line: String
    var daysSince: Int?
  }

  static func recoveries(
    exerciseDays: [ExerciseDay],
    catalog: [CatalogExercise],
    on today: Date,
    calendar: Calendar = HistoryStatsDates.calendar
  ) -> [Recovery] {
    let last = lastDay(exerciseDays, catalog: catalog, calendar: calendar)
    return RoutineGenerator.displayOrder.map { muscle in
      recovery(muscle, last: last[muscle], on: today, calendar: calendar)
    }
  }

  static func suggested(_ rows: [Recovery]) -> Set<MuscleGroup> {
    // Every row is "never" until some session has a day. Selecting them all
    // would start a new person on every muscle.
    guard rows.contains(where: { $0.daysSince != nil }) else { return [] }
    guard let highest = rows.map(\.percent).max() else { return [] }
    return Set(rows.lazy.filter { $0.percent == highest }.map(\.muscle))
  }

  static func date(fromHeading text: String, calendar: Calendar) -> Date? {
    guard let date = VaultDayKey.parse(text, calendar: calendar, strict: true) else { return nil }
    return calendar.startOfDay(for: date)
  }

  static func exerciseDays(
    workoutsNewestFirst: [[ExerciseRecord]],
    headingDaysNewestFirst: [Date?]
  ) -> [ExerciseDay] {
    var trained: [ExerciseDay] = []
    for (offset, exercises) in workoutsNewestFirst.enumerated() {
      guard headingDaysNewestFirst.indices.contains(offset),
        let day = headingDaysNewestFirst[offset]
      else { continue }
      trained.append(contentsOf: logged(exercises, on: day))
    }
    return trained
  }

  private static let windowDays = 7
  private static let fullRecovery = 100

  private static func logged(_ exercises: [ExerciseRecord], on day: Date) -> [ExerciseDay] {
    exercises.compactMap { exercise in
      let name = exercise.name.trimmingCharacters(in: .whitespacesAndNewlines)
      guard !name.isEmpty, !exercise.sets.isEmpty else { return nil }
      return ExerciseDay(name: name, day: day)
    }
  }

  private static func lastDay(
    _ exerciseDays: [ExerciseDay],
    catalog: [CatalogExercise],
    calendar: Calendar
  ) -> [MuscleGroup: Date] {
    let groups = groupsByName(catalog)
    var last: [MuscleGroup: Date] = [:]
    for entry in exerciseDays {
      let key = normalize(entry.name)
      guard !key.isEmpty else { continue }
      for muscle in groups[key, default: []] {
        last[muscle] = later(last[muscle], entry.day, calendar: calendar)
      }
    }
    return last
  }

  private static func groupsByName(_ catalog: [CatalogExercise]) -> [String: Set<MuscleGroup>] {
    var map: [String: Set<MuscleGroup>] = [:]
    for exercise in catalog {
      let key = normalize(exercise.name)
      guard !key.isEmpty else { continue }
      map[key, default: []].formUnion(groups(of: exercise))
    }
    return map
  }

  private static func groups(of exercise: CatalogExercise) -> Set<MuscleGroup> {
    var found: Set<MuscleGroup> = [exercise.muscleGroup]
    let tags = exercise.primaryMuscles + exercise.secondaryMuscles
    for tag in tags {
      let key = tag.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
      if let muscle = MuscleGroup(rawValue: key) {
        found.insert(muscle)
      }
    }
    return found
  }

  private static func later(_ current: Date?, _ next: Date, calendar: Calendar) -> Date {
    guard let current else { return next }
    let currentDay = calendar.startOfDay(for: current)
    let nextDay = calendar.startOfDay(for: next)
    return nextDay >= currentDay ? next : current
  }

  private static func recovery(
    _ muscle: MuscleGroup, last: Date?, on today: Date, calendar: Calendar
  ) -> Recovery {
    let days = daysSince(last, on: today, calendar: calendar)
    let percent = percent(days: days)
    return Recovery(
      muscle: muscle, percent: percent, line: line(percent: percent, days: days), daysSince: days)
  }

  private static func daysSince(_ last: Date?, on today: Date, calendar: Calendar) -> Int? {
    guard let last else { return nil }
    let start = calendar.startOfDay(for: last)
    let end = calendar.startOfDay(for: today)
    let days = calendar.dateComponents([.day], from: start, to: end).day ?? 0
    // A heading after today still counts as trained on today.
    return max(0, days)
  }

  private static func percent(days: Int?) -> Int {
    guard let days else { return fullRecovery }
    let scaled = Double(days) * Double(fullRecovery) / Double(windowDays)
    return min(fullRecovery, max(0, Int(scaled.rounded())))
  }

  private static func line(percent: Int, days: Int?) -> String {
    let when = days.map { "\($0)d ago" } ?? "never"
    return "\(percent)% · \(when)"
  }

  private static func normalize(_ name: String) -> String {
    name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
  }
}
