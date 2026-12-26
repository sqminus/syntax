import Foundation

/// The values an unselected exercise card shows in a row it has not logged yet,
/// chosen in the same order the focused card prefills: this workout's last
/// working set, then the matching set from the previous session.
enum StaticSetPrefill {
  static func draft(
    for exercise: ExerciseRecord, at index: Int, previousSessionSets: [SetRecord],
    targetDraft: SetEntryDraft? = nil, mode: ExerciseLoggingMode? = nil
  ) -> SetEntryDraft? {
    guard index >= exercise.sets.count else { return nil }
    let kind = SetTableKind.resolve(exercise: exercise, modeOverride: mode)
    let current = exercise.sets.last { !$0.warmup && kind.accepts($0) }
    if let current {
      var draft = SetEntryDraft.from(set: current, exerciseIndex: exercise.index)
      draft.warmup = false
      draft.note = ""
      draft.rpe = ""
      return draft
    }
    if let targetDraft,
      targetDraft.kind == .distance || (kind != .timed && kind.distanceUnit == nil)
    {
      return targetDraft
    }
    let past = previousSessionSets.filter { !$0.warmup && kind.accepts($0) }
    let number = ExerciseHistoryLookup.workingSetNumber(at: index, in: exercise)
    guard let source = corresponding(past, setNumber: number) else { return nil }
    var draft = SetEntryDraft.from(set: source, exerciseIndex: exercise.index)
    draft.warmup = false
    draft.note = ""
    draft.rpe = ""
    return draft
  }

  private static func corresponding(_ sets: [SetRecord], setNumber: Int) -> SetRecord? {
    guard !sets.isEmpty else { return nil }
    return setNumber <= sets.count ? sets[setNumber - 1] : sets.last
  }
}
