import Foundation

/// Plain-text answers for Siri and Shortcuts, built from already-read vault data.
enum IntentSummaries {
  static let defaultRecentCount = 5
  static let maxRecentCount = 20

  static func recentWorkouts(_ workouts: [HistoryWorkout], limit: Int) -> String {
    let count = min(max(limit, 1), maxRecentCount)
    let rows = HistoryListModel.rows(from: workouts).prefix(count)
    guard !rows.isEmpty else { return "No workouts yet." }
    return rows.map { "\($0.title) — \($0.subtitle)" }.joined(separator: "\n")
  }

  static func exerciseRecord(_ exercise: String, workouts: [HistoryWorkout]) -> String {
    let name = exercise.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !name.isEmpty else { return "Name an exercise." }
    let sessions = ExerciseHistoryLookup.orderedSessions(workouts)
    let rows = HistoryPersonalRecords.rows(in: sessions)
    let row =
      rows.first { sameName($0.name, name) }
      ?? HistoryPersonalRecords.matching(rows, query: name).first
    guard let row else { return "No logged sets for \(name)." }
    var lines = [row.name]
    for unit in row.units {
      let best = unit.bestSet
      let estimate = unit.bestEstimate
      lines.append(
        "Best set: \(HistoryRecordText.setLine(best)) (\(HistoryRecordText.date(best)))")
      lines.append(
        "Best e1RM: \(HistoryRecordText.estimateLine(estimate)) "
          + "(\(HistoryRecordText.date(estimate)))")
    }
    for mark in row.performances {
      let record = mark.performance
      lines.append(
        "\(record.recordTitle): \(record.display()) (\(mark.date ?? HistoryCopy.noDate))")
    }
    if let recent = recentSets(row.name, sessions: sessions) {
      lines.append(recent)
    }
    return lines.joined(separator: "\n")
  }

  static func nextWorkout(_ file: NextWorkoutFile?) -> String {
    guard let file, !file.exercises.isEmpty else { return "Nothing is planned next." }
    var lines = [file.displayTitle]
    lines += UpNextCopy.details(file)
    lines += file.exercises.map { exercise in
      exercise.target.map { "• \(exercise.name) — \($0)" } ?? "• \(exercise.name)"
    }
    return lines.joined(separator: "\n")
  }

  /// One exercise per line; a single line without targets may also be comma-separated.
  static func nextWorkoutFile(
    title: String, exercises: String, note: String? = nil, scheduled: String? = nil
  ) -> NextWorkoutFile? {
    var entries = exercises.split(whereSeparator: \.isNewline).map(String.init)
    if entries.count == 1, let only = entries.first, !only.contains("|") {
      entries = only.split(separator: ",").map(String.init)
    }
    let parsed = entries.compactMap(NextWorkoutFile.entry)
    guard !parsed.isEmpty else { return nil }
    let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
    return NextWorkoutFile(
      title: trimmedTitle.isEmpty ? NextWorkoutFile.defaultTitle : trimmedTitle,
      note: blankToNil(note), scheduled: blankToNil(scheduled), exercises: parsed)
  }

  private static func recentSets(
    _ name: String, sessions: [ExerciseHistoryLookup.IndexedSession]
  ) -> String? {
    for session in sessions {
      let sets = session.exercises.filter { sameName($0.name, name) }.flatMap(\.sets)
      guard !sets.isEmpty else { continue }
      let day = session.headingDay ?? HistoryCopy.noDate
      return "Last session (\(day)): " + sets.map(setText).joined(separator: ", ")
    }
    return nil
  }

  private static func setText(_ set: SetRecord) -> String {
    let raw = set.raw.trimmingCharacters(in: .whitespaces)
    let body = raw.hasPrefix("-") ? raw.dropFirst() : Substring(raw)
    return body.trimmingCharacters(in: .whitespaces)
  }

  private static func sameName(_ lhs: String, _ rhs: String) -> Bool {
    lhs.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
      == rhs.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
  }

  private static func blankToNil(_ text: String?) -> String? {
    guard let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty
    else { return nil }
    return trimmed
  }
}
