import Foundation

/// A row position in the focus table, usable as a sheet item.
struct FocusSetSlot: Identifiable, Equatable {
  let index: Int
  var id: Int { index }
}

/// A logged set the lifter asked to delete, held until they confirm.
struct PendingSetDeletion: Identifiable, Equatable {
  let index: Int
  let set: SetRecord
  var id: Int { index }
}

/// What a set row's number menu offers; `nil` when the row is read-only.
struct FocusSetMenuPolicy: Equatable {
  enum Removal: Equatable {
    case deleteLogged
    case removeUpcoming
  }

  var removal: Removal?

  static func make(
    state: FocusRowState, readOnly: Bool, rowCount: Int, loggedCount: Int
  ) -> FocusSetMenuPolicy? {
    guard !readOnly else { return nil }
    switch state {
    case .completed: return FocusSetMenuPolicy(removal: .deleteLogged)
    case .current: return FocusSetMenuPolicy(removal: nil)
    case .notStarted:
      // Planned rows can only go while remaining targets still cover every logged set.
      return FocusSetMenuPolicy(removal: rowCount - 1 >= loggedCount ? .removeUpcoming : nil)
    }
  }
}

extension FocusField {
  var row: Int {
    switch self {
    case .weight(let index), .reps(let index), .load(let index), .duration(let index),
      .distance(let index):
      index
    }
  }

  /// Rows from `slot` on shift up after a removal, so a field there would point at another set.
  func keptAfterRemoving(slot: Int) -> FocusField? {
    row < slot ? self : nil
  }
}

extension ExerciseFocusModel {
  func menuPolicy(at index: Int, readOnly: Bool) -> FocusSetMenuPolicy? {
    FocusSetMenuPolicy.make(
      state: state(at: index), readOnly: readOnly, rowCount: rowCount,
      loggedCount: exercise.sets.count)
  }

  func askToDelete(at index: Int) {
    guard let set = exercise.sets.focusElement(at: index) else { return }
    pendingDeletion = PendingSetDeletion(index: index, set: set)
  }

  /// Deletes only if the confirmed set still sits at the same slot; a save or delete that
  /// landed while the dialog was up must not redirect the delete to a neighbour.
  @discardableResult
  func confirmDeletion(_ pending: PendingSetDeletion) async -> Bool {
    pendingDeletion = nil
    guard exercise.sets.focusElement(at: pending.index) == pending.set else { return false }
    return await deleteNow(at: pending.index)
  }

  func clearRowState(from slot: Int) {
    if let noteTarget, noteTarget.index >= slot { self.noteTarget = nil }
    if let pendingDeletion, pendingDeletion.index >= slot { self.pendingDeletion = nil }
  }
}
