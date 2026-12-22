import Foundation

enum FinishCleanup {
  static func remaining(_ exercises: [ExerciseRecord]) -> [ExerciseRecord] {
    exercises.filter { !$0.sets.isEmpty }
  }

  static func canFinish(_ exercises: [ExerciseRecord]) -> Bool {
    !remaining(exercises).isEmpty
  }

  static func markdown(_ source: String, exercises: [ExerciseRecord]) -> String {
    let emptyOrdinals = Set(exercises.indices.filter { exercises[$0].sets.isEmpty })
    guard !emptyOrdinals.isEmpty else { return source }
    var output: [String] = []
    var ordinal = 0
    var dropping = false
    for line in source.components(separatedBy: "\n") {
      let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
      if trimmed.hasPrefix("## ") || trimmed.hasPrefix("### ") {
        dropping = emptyOrdinals.contains(ordinal)
        ordinal += 1
      } else if trimmed.hasPrefix("# ") || trimmed == "---" || trimmed == "*syntax*" {
        dropping = false
      }
      if !dropping || WorkoutNote.isQuote(trimmed) { output.append(line) }
    }
    return output.joined(separator: "\n")
  }

  static func finishedMarkdown(
    _ source: String, exercises: [ExerciseRecord], elapsedSeconds: UInt32? = nil
  ) throws -> String {
    let expected = remaining(exercises)
    guard !expected.isEmpty else { throw FinishError.empty }
    var cleaned = markdown(source, exercises: exercises)
    if let elapsedSeconds {
      cleaned = try editHeading(markdown: cleaned, edit: .setDuration(seconds: elapsedSeconds))
        .candidateMarkdown
    }
    let candidate = try applyCommand(markdown: cleaned, command: .finishWorkout).candidateMarkdown
    let actual = try parseDocument(markdown: candidate).exercises
    guard actual.elementsEqual(expected, by: { $0.name == $1.name && $0.sets == $1.sets }) else {
      throw FinishError.exercisesChanged
    }
    return candidate
  }
}

enum FinishError: Error {
  case empty
  case exercisesChanged
}
