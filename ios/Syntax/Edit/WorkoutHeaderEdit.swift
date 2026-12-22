import Foundation

enum WorkoutHeaderEdit {
  case note(String)
  case details(day: String?, duration: String?)

  func candidate(in source: String) -> String? {
    guard let before = try? parseDocument(markdown: source), before.editability == .editable else {
      return nil
    }
    var lines = WorkoutHeaderLines(source)
    var expected = before
    var note = before.sessionNote
    switch self {
    case .note(let text):
      let markdown = WorkoutNote.markdown(text)
      note = WorkoutNote.read(from: markdown)
      lines.replaceNote(with: markdown)
    case .details(let day, let duration):
      if let day, !Self.setDay(day, in: &lines, expected: &expected) { return nil }
      if let duration, !Self.setDuration(duration, in: &lines, expected: &expected) { return nil }
    }
    let candidate = lines.text
    guard let after = try? parseDocument(markdown: candidate),
      after.editability == .editable, after.heading == expected.heading,
      after.metadata == expected.metadata, after.exercises == expected.exercises,
      after.sessionNote == note
    else { return nil }
    return candidate
  }

  static func acceptsDuration(_ text: String) -> Bool {
    text.isEmpty
      || text.wholeMatch(
        of: #/(?:[0-9]{1,6}(?:s|min)|[0-9]{1,4}h(?: ?[0-9]{1,2}min)?)/#
      ) != nil
  }

  private static func setDay(
    _ day: String, in lines: inout WorkoutHeaderLines, expected: inout DocumentView
  ) -> Bool {
    guard HistoryDateText.validISO(day) != nil else { return false }
    let title = expected.heading?.title ?? ""
    let line = title.isEmpty ? "# \(day)" : "# \(day) \(title)"
    lines.replace(matching: { $0.hasPrefix("# ") || $0 == "#" }, with: line + "\n", atStart: true)
    expected.heading = HeadingView(date: day, title: title)
    return true
  }

  private static func setDuration(
    _ text: String, in lines: inout WorkoutHeaderLines, expected: inout DocumentView
  ) -> Bool {
    guard acceptsDuration(text) else { return false }
    let existing = expected.metadata.filter { $0.key.lowercased() == "duration" }
    guard existing.count <= 1 else { return false }
    let key = existing.first?.key ?? "duration"
    lines.replace(
      matching: { $0.prefix(while: { $0 != ":" }).lowercased() == "duration" && $0.contains(":") },
      with: text.isEmpty ? "" : "\(key): \(text)\n")
    if let index = expected.metadata.firstIndex(where: { $0.key == key }) {
      expected.metadata.remove(at: index)
      if !text.isEmpty {
        expected.metadata.insert(MetadataRecord(key: key, value: text), at: index)
      }
    } else if !text.isEmpty {
      expected.metadata.append(MetadataRecord(key: key, value: text))
    }
    return true
  }
}

private struct WorkoutHeaderLines {
  private var fragments: [String]
  private let newline: String

  init(_ source: String) {
    let lines = source.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
    let endings = source.filter(\.isNewline).map(String.init) + [""]
    fragments = zip(lines, endings).map { String($0) + $1 }
    newline = endings.first(where: { !$0.isEmpty }) ?? "\n"
  }

  var text: String { fragments.joined() }

  private var headerEnd: Int {
    fragments.firstIndex { line in
      let clean = line.trimmingCharacters(in: .whitespacesAndNewlines)
      return clean.hasPrefix("## ") || clean.hasPrefix("### ") || clean.hasPrefix("```")
        || clean == "---"
    } ?? fragments.endIndex
  }

  mutating func replaceNote(with markdown: String) {
    replace(WorkoutNote.quoteOffsets(in: fragments), with: markdown, defaultOffset: headerEnd)
  }

  mutating func replace(
    matching: (String) -> Bool, with markdown: String, atStart: Bool = false
  ) {
    let end = headerEnd
    let offsets = fragments[..<end].indices.filter {
      matching(fragments[$0].trimmingCharacters(in: .whitespacesAndNewlines))
    }
    replace(offsets, with: markdown, defaultOffset: atStart ? 0 : end)
  }

  private mutating func replace(_ offsets: [Int], with markdown: String, defaultOffset: Int) {
    let insertion = offsets.first ?? defaultOffset
    for offset in offsets.reversed() { fragments.remove(at: offset) }
    guard !markdown.isEmpty else { return }
    let needsBreak = insertion > 0 && fragments[insertion - 1].last?.isNewline == false
    let prefix = needsBreak ? newline : ""
    fragments.insert(prefix + markdown.replacingOccurrences(of: "\n", with: newline), at: insertion)
  }
}

extension DocumentView {
  func metadataValue(_ key: String) -> String? {
    metadata.first { $0.key.caseInsensitiveCompare(key) == .orderedSame }?.value
  }
}
