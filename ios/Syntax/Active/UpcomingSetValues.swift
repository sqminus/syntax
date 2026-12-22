import Foundation

enum UpcomingSetValues {
  /// An upcoming row shows the active row until that row has its own edit.
  static func draft(
    upcoming: Bool,
    ownEdit: SetEntryDraft?,
    active: SetEntryDraft,
    stored: SetEntryDraft
  ) -> SetEntryDraft {
    var values = stored
    if upcoming {
      values = active
      values.rpe = ""
      values.note = ""
      values.warmup = false
    }
    return ownEdit?.applied(to: values) ?? values
  }
}
