import Foundation

extension ExerciseFocusModel {
  func updateDraft(at index: Int, _ update: (inout SetEntryDraft) -> Void) {
    let previous = draft(at: index)
    var value = previous
    update(&value)
    value.trackChanges(from: previous, existing: overlays[index])
    overlays[index] = value
    onChange()
  }

  func beginEdit(at index: Int) {
    guard exercise.sets.focusElement(at: index) != nil else { return }
    overlays[index] = draft(at: index)
    editingIndex = index
    armedDeleteIndex = nil
  }

  func cancelEdit() {
    if let editingIndex { overlays.removeValue(forKey: editingIndex) }
    editingIndex = nil
  }

  @discardableResult
  func saveEdit() async -> Bool {
    guard let index = editingIndex, let spec = preparedDraft(at: index).spec() else { return false }
    let command = WorkoutCommand.editSet(
      exerciseIndex: exercise.index, setIndex: UInt32(index), draft: spec)
    guard await send(command) else { return false }
    replaceLoggedSet(at: index, with: spec)
    defaults.record(command, in: [exercise])
    overlays.removeValue(forKey: index)
    editingIndex = nil
    onChange()
    return true
  }

  @discardableResult
  func logCurrent() async -> Bool {
    let index = exercise.sets.count
    guard let spec = preparedDraft(at: index).spec() else { return false }
    let command = WorkoutCommand.addSet(exerciseIndex: exercise.index, draft: spec)
    let before = exercise.sets.count
    guard await send(command) else { return false }
    if exercise.sets.count == before {
      exercise.sets.append(FocusSetRecord.make(index: index, spec: spec))
    }
    overlays.removeValue(forKey: index)
    defaults.record(command, in: [exercise])
    onChange()
    return true
  }

  @discardableResult
  func requestDelete(at index: Int) async -> Bool {
    guard exercise.sets.indices.contains(index) else { return false }
    guard armedDeleteIndex == index else {
      armedDeleteIndex = index
      return false
    }
    let before = exercise.sets.count
    let nextTarget = max(1, targetSetCount - 1)
    guard await send(.deleteSet(exerciseIndex: exercise.index, setIndex: UInt32(index))) else {
      return false
    }
    if exercise.sets.count == before {
      exercise.sets.remove(at: index)
      FocusSetRecord.reindex(&exercise)
    }
    overlays = WorkoutMath.overlaysAfterDeleting(overlays, slot: index)
    defaults.targetSetCounts[exercise.index] = nextTarget
    armedDeleteIndex = nil
    editingIndex = nil
    clearRowState(from: index)
    onChange()
    return true
  }

  /// The confirmation dialog already asked, so this skips the arming tap.
  @discardableResult
  func deleteNow(at index: Int) async -> Bool {
    armedDeleteIndex = index
    return await requestDelete(at: index)
  }

  func fill(at index: Int, from set: SetRecord) {
    var value = SetEntryDraft.from(set: set, exerciseIndex: exercise.index)
    let existing = draft(at: index)
    value.warmup = existing.warmup
    value.note = existing.note
    value.rpe = existing.rpe
    overlays[index] = value
    onChange()
  }

  func toggleWarmup(at index: Int) async {
    guard exercise.sets.indices.contains(index) else {
      updateDraft(at: index) { $0.warmup.toggle() }
      return
    }
    var value = preparedDraft(at: index)
    value.warmup.toggle()
    guard let spec = value.spec() else { return }
    guard await send(.editSet(exerciseIndex: exercise.index, setIndex: UInt32(index), draft: spec))
    else { return }
    replaceLoggedSet(at: index, with: spec)
    onChange()
  }

  func clearDraft(at index: Int) {
    let existing = draft(at: index)
    var cleared = SetEntryDraft()
    cleared.exerciseIndex = exercise.index
    cleared.kind = existing.kind
    cleared.unit = existing.unit
    cleared.distanceUnit = activeDistanceUnit(at: index)
    cleared.warmup = existing.warmup
    cleared.changedFields = nil
    overlays[index] = cleared
    onChange()
  }

  func toggleMassUnit(at index: Int) {
    updateDraft(at: index) { draft in
      draft.unit = draft.unit == .kg ? .lbs : .kg
    }
  }

  func toggleBodyweight(at index: Int) async {
    guard exercise.sets.indices.contains(index), editingIndex != index else {
      updateDraft(at: index) {
        $0.bodyweight.toggle()
        if $0.bodyweight { $0.weight = "" }
      }
      return
    }
    var value = preparedDraft(at: index)
    value.bodyweight.toggle()
    if value.bodyweight { value.weight = "" }
    guard let spec = value.spec() else {
      beginEdit(at: index)
      updateDraft(at: index) { $0.bodyweight = value.bodyweight }
      return
    }
    guard await send(.editSet(exerciseIndex: exercise.index, setIndex: UInt32(index), draft: spec))
    else { return }
    overlays.removeValue(forKey: index)
    replaceLoggedSet(at: index, with: spec)
    onChange()
  }

  func toggleUnit(at index: Int) async {
    let next: MassUnitSpec = draft(at: index).unit == .kg ? .lbs : .kg
    guard exercise.sets.indices.contains(index), editingIndex != index else {
      updateDraft(at: index) { $0.unit = next }
      return
    }
    var value = preparedDraft(at: index)
    value.unit = next
    guard let spec = value.spec() else { return }
    guard await send(.editSet(exerciseIndex: exercise.index, setIndex: UInt32(index), draft: spec))
    else { return }
    overlays.removeValue(forKey: index)
    replaceLoggedSet(at: index, with: spec)
    onChange()
  }

  func step(_ field: FocusField, direction: Int) {
    switch field {
    case .weight(let index): stepWeight(at: index, by: direction)
    case .reps(let index): stepReps(at: index, by: direction)
    case .load(let index): stepLoad(at: index, by: direction)
    case .distance(let index): stepDistance(at: index, by: direction)
    case .duration(let index): stepDuration(at: index, by: direction)
    }
  }

  func next(after field: FocusField) -> FocusField? {
    switch field {
    case .weight(let row):
      .reps(row)
    case .load(let row):
      .distance(row)
    case .distance(let row):
      .duration(row)
    case .reps, .duration:
      nil
    }
  }

  func previous(before field: FocusField) -> FocusField? {
    switch field {
    case .reps(let row):
      draft(at: row).bodyweight ? nil : .weight(row)
    case .duration(let row):
      isTimed(row) ? nil : .distance(row)
    case .distance(let row):
      isLoadedDistance(row) ? .load(row) : nil
    case .weight, .load:
      nil
    }
  }

  func previousAvailable(at index: Int) -> Bool {
    previousSource(at: index) != nil
  }

  func fillFromPrevious(at index: Int) {
    guard let previous = previousSource(at: index) else { return }
    fill(at: index, from: previous)
  }

  private func replaceLoggedSet(at index: Int, with spec: SetSpec) {
    guard exercise.sets.indices.contains(index) else { return }
    exercise.sets[index] = FocusSetRecord.make(index: index, spec: spec)
  }

  private func previousSource(at index: Int) -> SetRecord? {
    exercise.sets.prefix(index).last { !$0.warmup } ?? previousWorkingSet(at: index)
  }

  private func stepWeight(at index: Int, by direction: Int) {
    updateDraft(at: index) { draft in
      guard !draft.bodyweight else { return }
      let amount = FocusKeyboardStep.amount(draft.unit)
      let value = (Double(draft.weight) ?? 0) + Double(direction) * amount
      draft.weight = SetEntryDraft.display(max(0, value))
    }
  }

  private func stepLoad(at index: Int, by direction: Int) {
    updateDraft(at: index) { draft in
      let amount = FocusKeyboardStep.amount(draft.unit)
      let value = (Double(draft.load) ?? 0) + Double(direction) * amount
      draft.load = SetEntryDraft.display(max(0, value))
    }
  }

  private func stepReps(at index: Int, by direction: Int) {
    updateDraft(at: index) { draft in
      draft.reps = String(max(0, (Int(draft.reps) ?? 0) + direction))
    }
  }

  private func stepDistance(at index: Int, by direction: Int) {
    let unit = activeDistanceUnit(at: index)
    let amount = FocusKeyboardStep.distanceAmount(unit)
    updateDraft(at: index) { draft in
      let stripped = DistanceUnit.strippingUnit(from: draft.distance)
      let value = (Double(stripped) ?? 0) + Double(direction) * amount
      draft.distanceUnit = unit
      draft.distance = SetEntryDraft.display(max(0, value))
    }
  }

  private func stepDuration(at index: Int, by direction: Int) {
    updateDraft(at: index) { draft in
      draft.duration = GymTimeFormatter.stepping(draft.duration, bySeconds: direction * 15)
    }
  }
}

enum FocusSetRecord {
  static func make(index: Int, spec: SetSpec) -> SetRecord {
    SetRecord(
      index: UInt32(index), raw: FocusLoggedLine.markdown(for: spec) ?? "",
      warmup: spec.warmup, note: spec.note, rpe: spec.rpe, body: body(for: spec))
  }

  static func reindex(_ exercise: inout ExerciseRecord) {
    for position in exercise.sets.indices {
      exercise.sets[position].index = UInt32(position)
    }
  }

  private static func body(for spec: SetSpec) -> SetBodyView {
    if let distance = spec.distance, let duration = spec.duration,
      let canonical = FocusLoggedLine.canonicalDistance(distance),
      FocusLoggedLine.isDuration(duration)
    {
      return .cardio(distance: canonical, duration: duration, load: cardioLoad(spec))
    }
    if let duration = spec.duration, spec.distance == nil {
      return .timed(duration: duration)
    }
    if let distance = spec.distance {
      return .distance(distance: distance)
    }
    let unit: SetUnitView = spec.bodyweight ? .bodyweight : (spec.unit == .lbs ? .lbs : .kg)
    return .load(weight: spec.weight, unit: unit, unitExplicit: true, reps: spec.reps ?? 0)
  }

  private static func cardioLoad(_ spec: SetSpec) -> CardioLoadView? {
    guard let weight = spec.weight, let unit = spec.unit else { return nil }
    return CardioLoadView(weight: weight, unit: unit)
  }
}
