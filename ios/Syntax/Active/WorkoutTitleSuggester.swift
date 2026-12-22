import Foundation

/// Derives an indicative title for a freestyle workout that was left as `"Workout"`.
enum WorkoutTitleSuggester {
  static func suggest(
    exercises: [ExerciseRecord],
    at date: Date = .now,
    calendar: Calendar = .current,
    lookup: [String: ExerciseCategory] = ExerciseCategory.bundledLookup
  ) -> String {
    let logged = exercises.filter { !$0.sets.isEmpty }
    let categories = logged.compactMap { ExerciseCategory.named($0.name, lookup: lookup) }
    if let inferred = categoryTitle(from: categories) {
      return inferred
    }
    return timeOfDayTitle(at: date, calendar: calendar)
  }

  private static func categoryTitle(from categories: [ExerciseCategory]) -> String? {
    guard !categories.isEmpty else { return nil }
    let unique = Set(categories)
    let strength = unique.subtracting([.core, .cardio])
    if strength.isEmpty {
      return unique.contains(.cardio) ? "Cardio" : "Core"
    }
    let hasUpper = strength.contains(.push) || strength.contains(.pull)
    let hasLower = strength.contains(.legs)
    if hasUpper && hasLower { return "Full Body" }
    if strength.contains(.push) && strength.contains(.pull) { return "Upper Body" }
    if strength == [.push] { return "Push" }
    if strength == [.pull] { return "Pull" }
    if strength == [.legs] { return "Legs" }
    return nil
  }

  private static func timeOfDayTitle(at date: Date, calendar: Calendar) -> String {
    let hour = calendar.component(.hour, from: date)
    switch hour {
    case 5..<12: return "Morning Workout"
    case 12..<17: return "Afternoon Workout"
    case 17..<22: return "Evening Workout"
    default: return "Night Workout"
    }
  }
}
