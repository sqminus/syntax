import Foundation

struct AppendedExercise: Equatable {
  var markdown: String
  var index: UInt32
}

/// Inserts one exercise heading the SDK will later address with AddSet.
enum ExerciseHeading {
  /// AddSet rejects an index that is not already a heading, so the heading is
  /// written first and kept only when parse still sees an editable exercise.
  static func appending(_ name: String, to source: String) -> AppendedExercise? {
    appendingAll([name], to: source)
  }

  /// A rejected name leaves the source untouched, so the file gains every heading or none.
  static func appendingAll(_ names: [String], to source: String) -> AppendedExercise? {
    let clean = names.compactMap(sanitize)
    guard clean.count == names.count, !clean.isEmpty else { return nil }
    guard let existing = try? parseDocument(markdown: source) else { return nil }
    guard existing.editability == .editable else { return nil }
    let candidate = clean.reduce(source) { inserted($1, into: $0) }
    return accepted(candidate, previousCount: existing.exercises.count, added: clean.count)
  }

  private static func sanitize(_ name: String) -> String? {
    let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return nil }
    guard trimmed.allSatisfy({ !$0.isNewline && $0 != "#" && $0 != "|" }) else { return nil }
    return trimmed
  }

  private static func inserted(_ name: String, into source: String) -> String {
    let heading = "## \(name)\n"
    if let range = source.range(of: "\n---") {
      return beforeFooter(source, range: range, heading: heading)
    }
    return source + gap(before: source) + heading
  }

  private static func beforeFooter(
    _ source: String,
    range: Range<String.Index>,
    heading: String
  ) -> String {
    let prefix = source[..<range.lowerBound]
    let suffix = source[range.lowerBound...]
    return prefix + gap(before: String(prefix)) + heading + suffix
  }

  private static func gap(before source: String) -> String {
    if source.isEmpty || source.hasSuffix("\n\n") { return "" }
    return source.hasSuffix("\n") ? "\n" : "\n\n"
  }

  private static func accepted(
    _ candidate: String, previousCount: Int, added: Int
  ) -> AppendedExercise? {
    guard let view = try? parseDocument(markdown: candidate) else { return nil }
    guard view.editability == .editable else { return nil }
    let insertedExercises = view.exercises.suffix(added)
    guard view.exercises.count == previousCount + added, let first = insertedExercises.first else {
      return nil
    }
    return AppendedExercise(markdown: candidate, index: first.index)
  }

  /// Rewrites one heading and keeps it only when a second parse changes nothing else.
  static func renaming(_ index: UInt32, to name: String, in source: String) -> String? {
    guard let clean = sanitize(name) else { return nil }
    guard let before = try? parseDocument(markdown: source) else { return nil }
    guard before.editability == .editable else { return nil }
    guard let exercise = before.exercises.first(where: { $0.index == index }) else { return nil }
    guard exercise.sets.isEmpty else { return nil }
    guard let candidate = replacingHeading(ordinal(of: index, in: before), with: clean, in: source)
    else { return nil }
    return acceptedRename(candidate, before: before, index: index, name: clean)
  }

  /// Deletes one empty heading. A logged set is refused because the cut cannot be undone.
  static func removing(_ index: UInt32, from source: String) -> String? {
    guard let before = try? parseDocument(markdown: source) else { return nil }
    guard before.editability == .editable else { return nil }
    guard let exercise = before.exercises.first(where: { $0.index == index }) else { return nil }
    guard exercise.sets.isEmpty else { return nil }
    guard let candidate = removingHeading(ordinal(of: index, in: before), in: source) else {
      return nil
    }
    return acceptedRemoval(candidate, before: before, index: index)
  }

  static func changingLogged(
    _ exercise: ExerciseRecord, in source: String, edit: (String) -> String?
  ) -> String? {
    guard let before = try? parseDocument(markdown: source), before.editability == .editable,
      let position = ordinal(of: exercise.index, in: before), before.exercises[position] == exercise
    else { return nil }
    var cleared = source
    for slot in exercise.sets.indices.reversed() {
      guard
        let result = try? applyCommand(
          markdown: cleared,
          command: .deleteSet(exerciseIndex: exercise.index, setIndex: UInt32(slot)))
      else { return nil }
      cleared = result.candidateMarkdown
    }
    var expected = before.exercises
    expected[position].sets = []
    guard let after = try? parseDocument(markdown: cleared),
      after.exercises == expected, after.heading == before.heading,
      after.metadata == before.metadata, after.sessionNote == before.sessionNote
    else { return nil }
    return edit(cleared)
  }

  private static func ordinal(of index: UInt32, in view: DocumentView) -> Int? {
    view.exercises.firstIndex { $0.index == index }
  }

  private static func replacingHeading(_ ordinal: Int?, with name: String, in source: String)
    -> String?
  {
    guard let ordinal else { return nil }
    return editedHeading(ordinal, in: source, replacement: name)
  }

  private static func removingHeading(_ ordinal: Int?, in source: String) -> String? {
    guard let ordinal else { return nil }
    return editedHeading(ordinal, in: source, replacement: nil)
  }

  private static func acceptedRename(
    _ candidate: String, before: DocumentView, index: UInt32, name: String
  ) -> String? {
    guard let after = try? parseDocument(markdown: candidate) else { return nil }
    guard renameKept(before, after, index: index, name: name) else { return nil }
    return candidate
  }

  private static func acceptedRemoval(
    _ candidate: String, before: DocumentView, index: UInt32
  ) -> String? {
    guard let after = try? parseDocument(markdown: candidate) else { return nil }
    guard removalKept(before, after, index: index) else { return nil }
    return candidate
  }

  private static func renameKept(
    _ before: DocumentView, _ after: DocumentView, index: UInt32, name: String
  ) -> Bool {
    guard after.editability == .editable else { return false }
    guard before.heading == after.heading, before.metadata == after.metadata else { return false }
    return sameExercises(before.exercises, after.exercises, renamed: index, to: name)
  }

  private static func sameExercises(
    _ before: [ExerciseRecord],
    _ after: [ExerciseRecord],
    renamed index: UInt32,
    to name: String
  ) -> Bool {
    guard before.count == after.count else { return false }
    for (left, right) in zip(before, after) {
      guard left.index == right.index, left.sets == right.sets, left.level == right.level else {
        return false
      }
      guard nameMatches(left, right, renamed: index, name: name) else { return false }
    }
    return true
  }

  private static func nameMatches(
    _ left: ExerciseRecord, _ right: ExerciseRecord, renamed index: UInt32, name: String
  ) -> Bool {
    if left.index == index { return right.name == name }
    return left.name == right.name && left.rawHeading == right.rawHeading
  }

  private static func removalKept(
    _ before: DocumentView, _ after: DocumentView, index: UInt32
  ) -> Bool {
    guard after.editability == .editable else { return false }
    guard before.heading == after.heading, before.metadata == after.metadata else { return false }
    let kept = before.exercises.filter { $0.index != index }
    guard kept.count + 1 == before.exercises.count, kept.count == after.exercises.count else {
      return false
    }
    for (left, right) in zip(kept, after.exercises) {
      guard left.name == right.name, left.sets == right.sets, left.level == right.level else {
        return false
      }
    }
    return true
  }

  private static func editedHeading(
    _ ordinal: Int, in source: String, replacement: String?
  ) -> String? {
    let trailingNewline = source.hasSuffix("\n")
    var lines = source.components(separatedBy: "\n")
    if trailingNewline, lines.last?.isEmpty == true { lines.removeLast() }
    guard let offset = headingLine(ordinal, in: lines) else { return nil }
    if let replacement {
      let marker = lines[offset].hasPrefix("### ") ? "###" : "##"
      let ending = lines[offset].hasSuffix("\r") ? "\r" : ""
      lines[offset] = "\(marker) \(replacement)\(ending)"
    } else {
      lines.remove(at: offset)
    }
    var text = lines.joined(separator: "\n")
    if trailingNewline { text.append("\n") }
    return text
  }

  private static func headingLine(_ ordinal: Int, in lines: [String]) -> Int? {
    var seen = 0
    for (offset, line) in lines.enumerated()
    where line.hasPrefix("## ") || line.hasPrefix("### ") {
      if seen == ordinal { return offset }
      seen += 1
    }
    return nil
  }
}
