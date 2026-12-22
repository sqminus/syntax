import Foundation

struct RoutineFile: Equatable {
  var title: String
  var exercises: [NextWorkoutExercise]
  var targets: [RoutineTarget] = []

  var exerciseNames: [String] { exercises.map(\.name) }

  init(title: String, exercises: [NextWorkoutExercise], targets: [RoutineTarget] = []) {
    self.title = title
    self.exercises = exercises
    self.targets = targets
  }

  init(title: String, exerciseNames: [String], targets: [RoutineTarget] = []) {
    self.title = title
    self.exercises = exerciseNames.map { NextWorkoutExercise(name: $0) }
    self.targets = targets
  }
}

/// One `- muscle: percent` line under `## Targets`.
struct RoutineTarget: Equatable {
  var muscle: String
  var percent: Int
}

struct RoutineFileWrite: Equatable {
  var slug: String
  var relativePath: String
  var markdown: String
}

extension RoutineFile {
  static func parse(_ markdown: String) -> RoutineFile {
    var routine = RoutineFile(title: "", exerciseNames: [])
    var section: String?
    for line in markdownLines(markdown) {
      if let heading = sectionHeading(line) {
        section = heading
        continue
      }
      if routine.title.isEmpty, let parsed = documentTitle(line) {
        routine.title = parsed
        section = nil
        continue
      }
      switch section {
      case exercisesHeading:
        if let entry = exerciseEntry(line) { routine.exercises.append(entry) }
      case targetsHeading: if let target = target(line) { routine.targets.append(target) }
      default: continue
      }
    }
    return routine
  }

  static func format(
    title: String, exerciseNames: [String], targets: [RoutineTarget] = []
  ) -> String {
    let bullets = exerciseNames.map { "- \($0)" }
    let lines = targets.map { "- \($0.muscle): \($0.percent)" }
    let markdown = format(title: title, bullets: bullets)
    guard !lines.isEmpty else { return markdown }
    return markdown + "\n" + ([targetsHeading] + lines).joined(separator: "\n") + "\n"
  }

  static func preservingTargets(from existing: String, in replacement: String) -> String {
    var targetLines: [Substring] = []
    var section: String?
    var hasTitle = false
    for raw in existing.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline) {
      let line = raw.trimmingCharacters(in: .whitespaces)
      if let heading = sectionHeading(line) {
        section = heading
      } else if !hasTitle, documentTitle(line) != nil {
        hasTitle = true
        section = nil
      }
      if section == targetsHeading { targetLines.append(raw) }
    }
    guard !targetLines.isEmpty else { return replacement }
    let targets = targetLines.joined(separator: "\n")
    return replacement + "\n" + (targets.hasSuffix("\n") ? targets : targets + "\n")
  }

  private static func format(title: String, bullets: [String]) -> String {
    let lines = ["# \(title)", "", exercisesHeading] + bullets
    return lines.joined(separator: "\n") + "\n"
  }

  static func slug(_ name: String) -> String {
    var output = ""
    var pendingDash = false
    for character in collapsed(name).lowercased() {
      if character.isLetter || character.isNumber {
        output.append(character)
        pendingDash = false
      } else if !output.isEmpty, !pendingDash {
        output.append("-")
        pendingDash = true
      }
    }
    if output.hasSuffix("-") {
      output.removeLast()
    }
    return output
  }

  static func write(name: String, exerciseNames: [String]) -> RoutineFileWrite? {
    write(name: name, exercises: exerciseNames.map { NextWorkoutExercise(name: collapsed($0)) })
  }

  static func write(name: String, exercises: [NextWorkoutExercise]) -> RoutineFileWrite? {
    let title = collapsed(name)
    let fileSlug = slug(title)
    let bullets = exercises.compactMap(NextWorkoutFile.bullet)
    guard !fileSlug.isEmpty, !bullets.isEmpty else { return nil }
    return RoutineFileWrite(
      slug: fileSlug,
      relativePath: "programs/\(fileSlug).md",
      markdown: format(title: title, bullets: bullets)
    )
  }
}

extension RoutineFile {
  private static let exercisesHeading = "## Exercises"
  private static let targetsHeading = "## Targets"
  private static let titlePrefix = "# "
  private static let sectionPrefix = "## "
  private static let bulletPrefix = "- "

  private static func markdownLines(_ markdown: String) -> [String] {
    markdown.split(whereSeparator: \.isNewline).map {
      $0.trimmingCharacters(in: .whitespaces)
    }
  }

  private static func sectionHeading(_ line: String) -> String? {
    guard line.hasPrefix(sectionPrefix) else { return nil }
    return line
  }

  private static func documentTitle(_ line: String) -> String? {
    guard line.hasPrefix(titlePrefix), !line.hasPrefix(sectionPrefix) else { return nil }
    let title = line.dropFirst(titlePrefix.count).trimmingCharacters(in: .whitespaces)
    guard !title.isEmpty else { return nil }
    return String(title)
  }

  private static func exerciseEntry(_ line: String) -> NextWorkoutExercise? {
    guard let body = bulletBody(line) else { return nil }
    guard let bar = body.firstIndex(of: "|") else {
      let name = body.trimmingCharacters(in: .whitespaces)
      return name.isEmpty ? nil : NextWorkoutExercise(name: name)
    }
    let name = body[..<bar].trimmingCharacters(in: .whitespaces)
    guard !name.isEmpty else { return nil }
    let target = body[body.index(after: bar)...].trimmingCharacters(in: .whitespaces)
    return NextWorkoutExercise(name: name, target: target.isEmpty ? nil : target)
  }

  private static func bulletBody(_ line: String) -> Substring? {
    guard line.hasPrefix(bulletPrefix) else { return nil }
    return line.dropFirst(bulletPrefix.count)
  }

  /// A line that is not a name and a whole number is skipped, so one typo keeps the rest.
  private static func target(_ line: String) -> RoutineTarget? {
    guard let body = bulletBody(line), let colon = body.lastIndex(of: ":") else { return nil }
    let muscle = body[..<colon].trimmingCharacters(in: .whitespaces)
    let value = body[body.index(after: colon)...].trimmingCharacters(in: .whitespaces)
    guard !muscle.isEmpty, let percent = Int(value), percent >= 0 else { return nil }
    return RoutineTarget(muscle: muscle, percent: percent)
  }

  private static func collapsed(_ name: String) -> String {
    name.split(whereSeparator: \.isWhitespace).joined(separator: " ")
  }

}
