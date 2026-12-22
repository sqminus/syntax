import Foundation

/// Exercise names and working-set counts copied from the newest logged workout.
struct RepeatLastPlan: Equatable, Sendable {
  var fileName: String
  var title: String
  var exerciseNames: [String]
  var setCounts: [Int]
  var targets: [String?] = []

  var exercises: [NextWorkoutExercise] {
    exerciseNames.enumerated().map { index, name in
      NextWorkoutExercise(name: name, target: targets.focusElement(at: index) ?? nil)
    }
  }

  static let fallbackTitle = "Workout"

  /// Newest first; a second entry lets `pick` skip the workout still open.
  static func candidates(from workouts: [HistoryWorkout]) -> [RepeatLastPlan] {
    candidates(in: HistoryListModel.ordered(workouts))
  }

  static func candidates(in ordered: [HistoryWorkout]) -> [RepeatLastPlan] {
    var plans: [RepeatLastPlan] = []
    for workout in ordered {
      guard let plan = make(workout) else { continue }
      plans.append(plan)
      if plans.count == 2 { break }
    }
    return plans
  }

  static func pick(_ candidates: [RepeatLastPlan], excludingPath path: String?) -> RepeatLastPlan? {
    let open = path.map { ($0 as NSString).lastPathComponent }
    return candidates.first { $0.fileName != open }
  }

  func targetSetCounts(for exercises: [ExerciseRecord]) -> [UInt32: Int] {
    guard exercises.map(\.name) == exerciseNames else { return [:] }
    return Dictionary(uniqueKeysWithValues: zip(exercises.map(\.index), setCounts))
  }

  var subtitle: String {
    let count = exerciseNames.count
    return "\(title) · \(count) \(count == 1 ? "exercise" : "exercises")"
  }

  static func make(_ workout: HistoryWorkout) -> RepeatLastPlan? {
    guard let parsed = workout.parsed else { return nil }
    let logged = parsed.exercises.filter { !$0.sets.isEmpty }
    guard !logged.isEmpty else { return nil }
    let heading = parsed.heading?.title.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    return RepeatLastPlan(
      fileName: workout.fileName,
      title: heading.isEmpty ? fallbackTitle : heading,
      exerciseNames: logged.map(\.name),
      setCounts: logged.map { exercise in max(1, exercise.sets.filter { !$0.warmup }.count) },
      targets: logged.map { NextWorkoutExercise(logged: $0).target }
    )
  }
}
