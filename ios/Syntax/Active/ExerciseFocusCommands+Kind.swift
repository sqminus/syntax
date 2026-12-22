import Foundation

extension ExerciseFocusModel {
  var loggingModeOverride: ExerciseLoggingMode? {
    defaults.loggingModeOverride(for: exercise)
  }

  func activeDistanceUnit(at index: Int) -> DistanceUnit {
    if let stored = defaults.distanceUnits[exercise.index] {
      return stored
    }
    if let unit = defaults.exerciseTargets[exercise.index]?.prescription?.distanceUnit {
      return unit
    }
    if let parsed = DistanceUnit.parsed(from: draft(at: index).distance) {
      return parsed
    }
    return FocusExerciseKind.defaultDistanceUnit(for: exercise)
  }

  func toggleDistanceUnit(at index: Int) {
    let next = activeDistanceUnit(at: index).toggled()
    defaults.distanceUnits[exercise.index] = next
    updateDraft(at: index) { draft in
      draft.distanceUnit = next
      let stripped = DistanceUnit.strippingUnit(from: draft.distance)
      if stripped != draft.distance {
        draft.distance = stripped
      }
    }
  }

  func isLoadedDistance(_ index: Int) -> Bool {
    trackStoredTarget()
    if let mode = loggingModeOverride {
      return mode == .loadDist
    }
    if let set = exercise.sets.focusElement(at: index) {
      if case .cardio(_, _, let load) = set.body, load != nil { return true }
      return FocusExerciseKind.isLoadedDistance(exercise)
    }
    return FocusExerciseKind.isLoadedDistance(exercise)
  }

  func isTimed(_ index: Int) -> Bool {
    trackStoredTarget()
    if let mode = loggingModeOverride {
      return mode == .timed
    }
    if let set = exercise.sets.focusElement(at: index) {
      if case .timed = set.body { return true }
      return false
    }
    if FocusExerciseKind.kind(of: exercise) == .timed { return true }
    let entry = draft(at: index)
    return entry.kind == .distance && trimmed(entry.distance).isEmpty
      && !trimmed(entry.duration).isEmpty
  }

  func isCardio(_ index: Int) -> Bool {
    trackStoredTarget()
    if let mode = loggingModeOverride {
      return mode == .distTime
    }
    if isLoadedDistance(index) { return false }
    if let set = exercise.sets.focusElement(at: index) {
      switch set.body {
      case .cardio, .distance: return true
      default: return false
      }
    }
    if FocusExerciseKind.kind(of: exercise) == .cardio { return true }
    let entry = draft(at: index)
    return entry.kind == .distance && !trimmed(entry.distance).isEmpty
      && !trimmed(entry.duration).isEmpty
  }

  func preparedDraft(at index: Int) -> SetEntryDraft {
    var value = draft(at: index)
    value.distanceUnit = activeDistanceUnit(at: index)
    return value.preparedForEntry(
      cardio: isCardio(index),
      timed: isTimed(index),
      loadedDistance: isLoadedDistance(index)
    )
  }

  // The header counts from the workout model's stored target, which does not
  // see the catalog. Writing 1 makes that count match this card.
  func applyExerciseKind(custom: [CatalogExercise] = FocusExerciseKind.customCatalog) {
    let resolved = FocusExerciseKind.kind(of: exercise, custom: custom)
    guard resolved == .cardio || resolved == .timed else { return }
    guard defaults.targetSetCounts[exercise.index] == nil else { return }
    defaults.targetSetCounts[exercise.index] = 1
    onChange()
  }

  private func trackStoredTarget() {
    // Reading the stored count marks this row to redraw when the card writes
    // it after loading exercises.json. The catalog copy is not observed.
    _ = defaults.targetSetCounts[exercise.index]
  }

  private func trimmed(_ text: String) -> String {
    text.trimmingCharacters(in: .whitespacesAndNewlines)
  }
}
