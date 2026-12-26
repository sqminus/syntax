import Foundation

enum UpcomingSetValues {
  /// An upcoming row inherits non-empty fields from the active working row
  /// until that upcoming row has its own explicit per-field edit.
  static func draft(
    upcoming: Bool,
    ownEdit: SetEntryDraft?,
    active: SetEntryDraft,
    stored: SetEntryDraft
  ) -> SetEntryDraft {
    var values = stored
    if upcoming {
      values.kind = active.kind
      if active.bodyweight {
        values.bodyweight = true
        values.weight = ""
      } else {
        if !active.weight.isEmpty {
          values.bodyweight = false
          values.weight = active.weight
        }
        values.unit = active.unit
      }
      if !active.reps.isEmpty {
        values.reps = active.reps
      }
      if !active.distance.isEmpty {
        values.distance = active.distance
        values.distanceUnit = active.distanceUnit
      }
      if !active.duration.isEmpty {
        values.duration = active.duration
      }
      if !active.load.isEmpty {
        values.load = active.load
        values.unit = active.unit
      }
      values.rpe = ""
      values.note = ""
      values.warmup = false
    }
    return ownEdit?.applied(to: values) ?? values
  }
}
