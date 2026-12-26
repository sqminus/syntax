import Foundation

/// Reads `schedule.md` and `goals.md`, and marks a scheduled day done, through the open vault.
struct PlanningVault: Sendable {
  let vault: VaultStore

  func load() async -> VaultPlanning {
    async let schedule = text(VaultPlanning.schedulePath)
    async let goals = text(VaultPlanning.goalsPath)
    return VaultPlanning(scheduleMarkdown: await schedule ?? "", goalsMarkdown: await goals ?? "")
  }

  /// The earliest planned session on or after `today`.
  func nextPlanned(today: Date = .now, calendar: Calendar = HistoryStatsDates.calendar) async
    -> ScheduledSession?
  {
    guard let markdown = await text(VaultPlanning.schedulePath),
      let entry = try? nextPlannedEntry(
        markdown: markdown, onOrAfter: PlanningDates.dayKey(today, calendar: calendar))
    else { return nil }
    let goals = readGoals(markdown: await text(VaultPlanning.goalsPath) ?? "").goals
    let session = await session(for: entry, goals: goals)
    return session.exercises.isEmpty ? nil : session
  }

  /// Uses the entry's own exercises, or the `routine:` program when it lists none.
  func session(for entry: ScheduleEntryRecord, goals: [GoalRecord]) async -> ScheduledSession {
    var exercises = entry.exercises.map { NextWorkoutExercise(name: $0.name, target: $0.target) }
    if exercises.isEmpty, let routine = entry.routine, let source = await routineText(routine) {
      exercises = RoutineFile.parse(source).exercises
    }
    let goal = entry.goal.flatMap { id in goals.first { $0.id == id } }
    return ScheduledSession(
      date: entry.date, title: entry.title, goalTitle: goal?.title ?? entry.goal,
      routine: entry.routine, note: entry.note, exercises: exercises,
      revision: try? entry.revision())
  }

  /// Sets the planned entry on `date` to completed. Leaves a file with parse errors untouched.
  func markCompleted(date: String, revision: String? = nil) async -> Bool {
    guard let root = await vault.openRoot(),
      case .success((let data, let sha256)) = await vault.read(relativePath: path, root: root),
      let source = String(data: data, encoding: .utf8),
      let updated = ScheduleCompletion.markCompleted(source, date: date, revision: revision)
    else { return false }
    let result = await vault.commit(
      relativePath: path, contents: Data(updated.utf8), expectedSHA256: sha256, root: root)
    if case .success = result { return true }
    return false
  }

  private var path: String { VaultPlanning.schedulePath }

  private func text(_ path: String) async -> String? {
    guard case .success((let data, _)) = await vault.read(relativePath: path) else { return nil }
    return String(data: data, encoding: .utf8)
  }

  private func routineText(_ name: String) async -> String? {
    let slug = name.hasSuffix(".md") ? String(name.dropLast(3)) : name
    guard !slug.contains("/"), !slug.hasPrefix(".") else { return nil }
    return await text("programs/\(slug).md")
  }
}

enum ScheduleCompletion {
  /// The rewritten `schedule.md`, or nil when nothing on `date` is planned or the file has errors.
  static func markCompleted(_ markdown: String, date: String, revision: String? = nil) -> String? {
    let view = readSchedule(markdown: markdown)
    guard view.errors.isEmpty, view.warnings.isEmpty,
      let index = view.entries.firstIndex(where: { $0.date == date && $0.status == .planned })
    else { return nil }
    if let revision, (try? view.entries[index].revision()) != revision { return nil }
    var entries = view.entries
    entries[index].status = .completed
    return try? writeSchedule(entries: entries)
  }
}
