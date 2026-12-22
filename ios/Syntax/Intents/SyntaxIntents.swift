import AppIntents
import Foundation

struct GetRecentWorkoutsIntent: AppIntent {
  static let title: LocalizedStringResource = "Get Recent Workouts"
  static let description = IntentDescription("Lists your latest workouts from your Syntax vault.")

  @Parameter(title: "Count", default: 5, inclusiveRange: (1, 20))
  var count: Int

  func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
    let limit = min(max(count, 1), IntentSummaries.maxRecentCount)
    let text = try await IntentVault.using { vault in
      IntentSummaries.recentWorkouts(await vault.workouts(limit: limit), limit: limit)
    }
    return .result(value: text, dialog: "\(text)")
  }
}

struct GetExercisePRIntent: AppIntent {
  static let title: LocalizedStringResource = "Get Exercise Record"
  static let description = IntentDescription(
    "Shows the best set, estimated one-rep max and latest sets for an exercise.")

  @Parameter(title: "Exercise")
  var exercise: String

  func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
    let name = exercise
    let text = try await IntentVault.using { vault in
      IntentSummaries.exerciseRecord(name, workouts: await vault.workouts())
    }
    return .result(value: text, dialog: "\(text)")
  }
}

struct GetNextWorkoutIntent: AppIntent {
  static let title: LocalizedStringResource = "Get Up Next"
  static let description = IntentDescription("Reads the workout planned in Up Next.")

  func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
    let text = try await IntentVault.using { vault in
      IntentSummaries.nextWorkout(await NextWorkoutVault(vault: vault.store).load()?.file)
    }
    return .result(value: text, dialog: "\(text)")
  }
}

struct SetNextWorkoutIntent: AppIntent {
  static let title: LocalizedStringResource = "Set Up Next"
  static let description = IntentDescription(
    "Plans the next workout. Put one exercise per line, optionally as “Name | Target”.")

  @Parameter(title: "Title", default: "Up Next")
  var workoutTitle: String

  @Parameter(title: "Exercises", inputOptions: String.IntentInputOptions(multiline: true))
  var exercises: String

  @Parameter(title: "Note")
  var note: String?

  @Parameter(title: "Scheduled")
  var scheduled: String?

  func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
    guard
      let file = IntentSummaries.nextWorkoutFile(
        title: workoutTitle, exercises: exercises, note: note, scheduled: scheduled)
    else { throw IntentError.noExercises }
    let saved = try await IntentVault.using { vault in
      await NextWorkoutVault(vault: vault.store).save(file)
    }
    guard saved else { throw IntentError.saveFailed }
    let text = IntentSummaries.nextWorkout(file)
    return .result(value: text, dialog: "\(text)")
  }
}

struct SyntaxAppShortcuts: AppShortcutsProvider {
  static var appShortcuts: [AppShortcut] {
    AppShortcut(
      intent: GetNextWorkoutIntent(),
      phrases: ["What's up next in \(.applicationName)", "\(.applicationName) up next"],
      shortTitle: "Up Next", systemImageName: "list.bullet")
    AppShortcut(
      intent: GetRecentWorkoutsIntent(),
      phrases: ["Show my recent workouts in \(.applicationName)", "\(.applicationName) history"],
      shortTitle: "Recent Workouts", systemImageName: "clock")
    AppShortcut(
      intent: GetExercisePRIntent(),
      phrases: ["Get my record in \(.applicationName)", "\(.applicationName) personal record"],
      shortTitle: "Exercise Record", systemImageName: "trophy")
    AppShortcut(
      intent: SetNextWorkoutIntent(),
      phrases: ["Plan my next workout in \(.applicationName)", "Set \(.applicationName) up next"],
      shortTitle: "Set Up Next", systemImageName: "square.and.pencil")
  }
}
