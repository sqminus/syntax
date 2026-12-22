import Foundation

/// Rewrites the `# date title` line and keeps it only when a second parse changes nothing else.
enum WorkoutTitleHeading {
  static func renaming(to title: String, in source: String) -> String? {
    guard let clean = sanitize(title) else { return nil }
    guard let before = try? parseDocument(markdown: source) else { return nil }
    guard before.editability == .editable, let heading = before.heading else { return nil }
    guard heading.title != clean else { return nil }
    let line = "# " + (heading.date.map { "\($0) " } ?? "") + clean
    guard let candidate = replacingFirstHeading(in: source, with: line) else { return nil }
    guard let after = try? parseDocument(markdown: candidate) else { return nil }
    guard after.editability == .editable,
      after.heading == HeadingView(date: heading.date, title: clean),
      after.metadata == before.metadata, after.exercises == before.exercises
    else { return nil }
    return candidate
  }

  static func sanitize(_ title: String) -> String? {
    let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty, !trimmed.contains(where: \.isNewline) else { return nil }
    return trimmed
  }

  private static func replacingFirstHeading(in source: String, with line: String) -> String? {
    var lines = source.components(separatedBy: "\n")
    guard let offset = lines.firstIndex(where: { $0.hasPrefix("# ") || $0 == "#" }) else {
      return nil
    }
    lines[offset] = lines[offset].hasSuffix("\r") ? line + "\r" : line
    return lines.joined(separator: "\n")
  }
}
