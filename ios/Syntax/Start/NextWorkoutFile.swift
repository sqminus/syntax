import Foundation

/// The single planned session in `<vault>/next.md`.
struct NextWorkoutFile: Equatable, Sendable {
  var title: String
  var note: String?
  var scheduled: String?
  var exercises: [NextWorkoutExercise]

  static let relativePath = "next.md"
  static let defaultTitle = "Up Next"

  var exerciseNames: [String] { exercises.map(\.name) }

  /// The title a started workout gets; a file without one still starts.
  var displayTitle: String { title.isEmpty ? Self.defaultTitle : title }
}

/// One `- Name` or `- Name | Target` line under `## Exercises`.
struct NextWorkoutExercise: Equatable, Hashable, Sendable {
  var name: String
  var target: String?
}

extension NextWorkoutFile {
  static func parse(_ markdown: String) -> NextWorkoutFile {
    var file = NextWorkoutFile(title: "", exercises: [])
    var section: String?
    for line in markdownLines(markdown) {
      if line.hasPrefix(sectionPrefix) {
        section = line
        continue
      }
      if file.title.isEmpty, let parsed = documentTitle(line) {
        file.title = parsed
        section = nil
        continue
      }
      if section == exercisesHeading {
        if let exercise = exercise(line) { file.exercises.append(exercise) }
      } else if section == nil {
        readField(line, into: &file)
      }
    }
    return file
  }

  static func format(_ file: NextWorkoutFile) -> String {
    var lines = ["# \(collapsed(file.title).isEmpty ? defaultTitle : collapsed(file.title))", ""]
    let fields = [(noteKey, file.note), (scheduledKey, file.scheduled)]
      .compactMap { key, value in nonEmpty(value).map { "\(key): \($0)" } }
    if !fields.isEmpty {
      lines += fields + [""]
    }
    lines.append(exercisesHeading)
    lines += file.exercises.compactMap { exercise in
      bullet(NextWorkoutExercise(name: collapsed(exercise.name), target: exercise.target))
    }
    return lines.joined(separator: "\n") + "\n"
  }

  /// One exercise typed as `Name` or `Name | Target`, as in a bullet without its dash.
  static func entry(_ text: String) -> NextWorkoutExercise? {
    exercise(bulletPrefix + text.trimmingCharacters(in: .whitespaces))
  }

  static func bullet(_ exercise: NextWorkoutExercise) -> String? {
    guard let name = nonEmpty(exercise.name) else { return nil }
    guard let target = nonEmpty(exercise.target) else { return "- \(name)" }
    return "- \(name) | \(target)"
  }
}

extension NextWorkoutFile {
  private static let exercisesHeading = "## Exercises"
  private static let titlePrefix = "# "
  private static let sectionPrefix = "## "
  private static let bulletPrefix = "- "
  private static let noteKey = "note"
  private static let scheduledKey = "scheduled"
  private static let targetSeparator: Character = "|"

  private static func markdownLines(_ markdown: String) -> [String] {
    markdown.split(whereSeparator: \.isNewline).map {
      $0.trimmingCharacters(in: .whitespaces)
    }
  }

  private static func documentTitle(_ line: String) -> String? {
    guard line.hasPrefix(titlePrefix) else { return nil }
    return nonEmpty(String(line.dropFirst(titlePrefix.count)))
  }

  private static func readField(_ line: String, into file: inout NextWorkoutFile) {
    guard let colon = line.firstIndex(of: ":") else { return }
    let key = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
    let value = nonEmpty(String(line[line.index(after: colon)...]))
    switch key {
    case noteKey: file.note = value
    case scheduledKey: file.scheduled = value
    default: return
    }
  }

  private static func exercise(_ line: String) -> NextWorkoutExercise? {
    guard line.hasPrefix(bulletPrefix) else { return nil }
    let body = line.dropFirst(bulletPrefix.count)
    guard let bar = body.firstIndex(of: targetSeparator) else {
      return nonEmpty(String(body)).map { NextWorkoutExercise(name: $0) }
    }
    guard let name = nonEmpty(String(body[..<bar])) else { return nil }
    let target = nonEmpty(String(body[body.index(after: bar)...]))
    return NextWorkoutExercise(name: name, target: target)
  }

  private static func nonEmpty(_ text: String?) -> String? {
    guard let text else { return nil }
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    return trimmed.isEmpty ? nil : trimmed
  }

  private static func collapsed(_ name: String) -> String {
    name.split(whereSeparator: \.isWhitespace).joined(separator: " ")
  }
}
