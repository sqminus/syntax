import Foundation

struct SetAnnotation: Equatable {
  var rpe = ""
  var note = ""

  static let rpeChoices = ["6", "6.5", "7", "7.5", "8", "8.5", "9", "9.5", "10"]

  var isEmpty: Bool { Self.clean(rpe).isEmpty && Self.clean(note).isEmpty }

  /// "RPE 8 · paused reps", or nil when the set carries neither.
  var line: String? {
    var parts: [String] = []
    let rpeText = Self.clean(rpe)
    if !rpeText.isEmpty { parts.append("RPE \(rpeText)") }
    let noteText = Self.clean(note)
    if !noteText.isEmpty { parts.append(noteText) }
    return parts.isEmpty ? nil : parts.joined(separator: " · ")
  }

  /// The set line wraps a note in double quotes on one line, so neither may appear inside it.
  static func storableNote(_ text: String) -> String {
    let flattened = text.replacingOccurrences(of: "\"", with: "'")
      .components(separatedBy: .newlines).joined(separator: " ")
    return clean(flattened)
  }

  private static func clean(_ text: String) -> String {
    text.trimmingCharacters(in: .whitespacesAndNewlines)
  }
}

extension ExerciseFocusModel {
  /// An upcoming row without its own edit mirrors the open row's values, but not its note.
  func annotation(at index: Int) -> SetAnnotation {
    let source: SetEntryDraft?
    switch state(at: index) {
    case .notStarted: source = overlays[index]
    case .current, .completed: source = draft(at: index)
    }
    guard let source else { return SetAnnotation() }
    return SetAnnotation(rpe: source.rpe, note: source.note)
  }

  @discardableResult
  func saveAnnotation(_ annotation: SetAnnotation, at index: Int) async -> Bool {
    let rpe = annotation.rpe.trimmingCharacters(in: .whitespacesAndNewlines)
    let note = SetAnnotation.storableNote(annotation.note)
    guard state(at: index) == .completed, editingIndex != index else {
      updateDraft(at: index) {
        $0.rpe = rpe
        $0.note = note
      }
      return true
    }
    var value = preparedDraft(at: index)
    value.rpe = rpe
    value.note = note
    guard let spec = value.spec() else { return false }
    let command = WorkoutCommand.editSet(
      exerciseIndex: exercise.index, setIndex: UInt32(index), draft: spec)
    guard await send(command) else { return false }
    exercise.sets[index] = FocusSetRecord.make(index: index, spec: spec)
    onChange()
    return true
  }
}
