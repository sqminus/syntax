import Foundation

extension ExerciseFocusModel {
  func skipCurrent() {
    let next = targetSetCount - 1
    // Logged rows are not a target slot, so the count stops at the sets already written.
    guard next >= exercise.sets.count else { return }
    if let editingIndex, editingIndex >= next { self.editingIndex = nil }
    overlays = overlays.filter { $0.key < next }
    defaults.targetSetCounts[exercise.index] = next
    onChange()
  }

  func removeUpcoming(at index: Int) {
    guard state(at: index) == .notStarted else { return }
    let next = targetSetCount - 1
    guard next >= exercise.sets.count else { return }
    overlays = WorkoutMath.overlaysAfterDeleting(overlays, slot: index).filter { $0.key < next }
    defaults.targetSetCounts[exercise.index] = next
    clearRowState(from: index)
    onChange()
  }
}
