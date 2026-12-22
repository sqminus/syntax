import Foundation
import SwiftUI

enum WorkoutNote {
  static func markdown(_ note: String?) -> String {
    lines(note ?? "").map { "> \($0)\n" }.joined()
  }

  private static func lines(_ markdown: String) -> [String] {
    markdown.split(whereSeparator: \.isNewline).map {
      $0.trimmingCharacters(in: .whitespaces)
    }.filter { !$0.isEmpty }
  }

  static func isQuote(_ line: String) -> Bool { line == ">" || line.hasPrefix("> ") }

  static func read(from markdown: String) -> String? {
    let source = lines(markdown)
    let notes = quoteOffsets(in: source).compactMap { offset -> String? in
      let text = String(source[offset].dropFirst()).trimmingCharacters(in: .whitespaces)
      return text.isEmpty ? nil : text
    }
    return notes.isEmpty ? nil : notes.joined(separator: "\n")
  }

  static func quoteOffsets(in lines: [String]) -> [Int] {
    var fence: String?
    var offsets: [Int] = []
    for (offset, line) in lines.enumerated() {
      let clean = line.trimmingCharacters(in: .whitespacesAndNewlines)
      if let marker = fence {
        if clean.hasPrefix(marker),
          clean.allSatisfy({ $0 == marker.first || $0.isWhitespace })
        {
          fence = nil
        }
      } else if let character = clean.first, character == "`" || character == "~",
        case let run = clean.prefix(while: { $0 == character }), run.count >= 3
      {
        fence = String(run)
      } else if clean == "---" {
        break
      } else if isQuote(clean) {
        offsets.append(offset)
      }
    }
    return offsets
  }

}

extension DocumentView {
  var sessionNote: String? { WorkoutNote.read(from: formatted) }
}

struct WorkoutNoteCard: View {
  let note: String

  @PaletteScheme private var colorScheme

  var body: some View {
    HStack(alignment: .top, spacing: DesignTokens.Spacing.sm) {
      Image(systemName: "note.text")
        .font(DesignTokens.font(.body))
        .foregroundStyle(DesignTokens.color(.ink2, scheme: colorScheme))
        .accessibilityHidden(true)
      Text(note)
        .font(DesignTokens.font(.body))
        .foregroundStyle(DesignTokens.color(.ink1, scheme: colorScheme))
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
    .syntaxCard(padding: DesignTokens.Spacing.md)
  }
}
