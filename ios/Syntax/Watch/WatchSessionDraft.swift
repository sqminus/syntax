import Foundation

extension WatchSessionModel {
  var heroLayout: WatchHeroLayout {
    switch exerciseKind {
    case .load:
      .load(
        weight: WatchHeroField(focus: .weight, text: weightHeroText),
        reps: WatchHeroField(focus: .reps, text: repsText))
    case .bodyweight:
      .bodyweight(reps: WatchHeroField(focus: .reps, text: repsText))
    case .timed:
      .timed(duration: WatchHeroField(focus: .duration, text: durationText))
    case .distance:
      .distance(
        distance: WatchHeroField(focus: .distance, text: distanceText),
        duration: showsDuration ? WatchHeroField(focus: .duration, text: durationText) : nil,
        weight: draftWeight == nil || draftUnit == .bw
          ? nil : WatchHeroField(focus: .weight, text: weightHeroText))
    }
  }

  var weightHeroText: String {
    guard draftUnit != .bw else { return "BW" }
    guard let draftWeight else { return "—" }
    return Self.format(draftWeight)
  }

  var repsText: String { "\(draftReps)" }

  var durationText: String { WatchDurationText.display(seconds: draftDurationSeconds) }

  var showsDuration: Bool { draftIncludesDuration || exerciseKind == .timed }

  var distanceText: String {
    WatchDistanceText.format(draftDistanceValue, unit: draftDistanceUnit)
  }

  var canSelectPrevious: Bool { neighbor(delta: -1) != nil }
  var canSelectNext: Bool { neighbor(delta: 1) != nil }

  var focusFields: [WatchCrownFocus] {
    switch exerciseKind {
    case .load: [.weight, .reps]
    case .bodyweight: [.reps]
    case .timed: [.duration]
    case .distance:
      if draftUnit == .bw || draftWeight == nil {
        [.distance, .duration]
      } else {
        [.distance, .duration, .weight]
      }
    }
  }

  var durationStep: Int { draftDurationSeconds < 120 ? 5 : 15 }

  var distanceStep: Double { draftDistanceUnit == .m ? 10 : 0.1 }

  func toggleFocus() {
    let fields = focusFields
    guard let index = fields.firstIndex(of: focus) else {
      focus = fields.first ?? .reps
      return
    }
    focus = fields[(index + 1) % fields.count]
  }

  func crownChanged(_ value: Double) {
    crownValue = value
    switch focus {
    case .weight:
      guard draftUnit != .bw else { return }
      draftWeight = max(0, (value * 2).rounded() / 2)
    case .reps:
      draftReps = max(1, Int(value.rounded()))
    case .duration:
      draftDurationSeconds = max(5, Int(value.rounded()) * durationStep)
      draftIncludesDuration = true
    case .distance:
      draftDistanceValue = max(distanceStep, (value * distanceStep * 10).rounded() / 10)
    }
  }

  func selectPreviousExercise() { selectNeighbor(delta: -1) }
  func selectNextExercise() { selectNeighbor(delta: 1) }

  func adoptExerciseSelection(
    previous: WatchWorkoutSnapshot?, snapshot: WatchWorkoutSnapshot
  ) {
    if previous?.sessionId != snapshot.sessionId {
      followsPhoneExercise = true
      selectedExerciseIndex = snapshot.currentExerciseIndex
    } else if followsPhoneExercise,
      previous?.currentExerciseIndex != snapshot.currentExerciseIndex
    {
      selectedExerciseIndex = snapshot.currentExerciseIndex
    }
    if selectedExerciseIndex == nil { selectedExerciseIndex = snapshot.currentExerciseIndex }
  }

  func shouldReloadDraft(
    previous: WatchWorkoutSnapshot?, snapshot: WatchWorkoutSnapshot
  ) -> Bool {
    previous?.sessionId != snapshot.sessionId
      || previous?.currentExercise.completedSets != snapshot.currentExercise.completedSets
      || previous?.orderedExercises.map(\.completedSets)
        != snapshot.orderedExercises.map(\.completedSets)
  }

  func loadDraft(from exercise: WatchExerciseSnapshot) {
    draftWeight = exercise.weight
    draftReps = exercise.reps ?? 1
    draftUnit = exercise.weightUnit
    draftDurationSeconds = exercise.durationSeconds ?? 60
    draftIncludesDuration =
      exercise.resolvedKind == .timed || exercise.durationSeconds != nil
    draftDistanceUnit = exercise.distanceUnit ?? .km
    draftDistanceValue = exercise.distanceValue ?? (draftDistanceUnit == .m ? 100 : 1)
    focus = focusFields.first ?? .reps
    syncCrownFromDraft()
  }

  func syncCrownFromDraft() {
    switch focus {
    case .weight:
      crownValue = draftWeight ?? 0
    case .reps:
      crownValue = Double(draftReps)
    case .duration:
      crownValue = Double(draftDurationSeconds / durationStep)
    case .distance:
      crownValue = draftDistanceValue / distanceStep
    }
  }

  func selectNeighbor(delta: Int) {
    guard let next = neighbor(delta: delta) else { return }
    followsPhoneExercise = next.index == snapshot?.currentExerciseIndex
    selectedExerciseIndex = next.index
    loadDraft(from: next)
  }

  func neighbor(delta: Int) -> WatchExerciseSnapshot? {
    guard let snapshot, let current,
      let offset = snapshot.orderedExercises.firstIndex(where: { $0.index == current.index })
    else { return nil }
    let next = offset + delta
    guard snapshot.orderedExercises.indices.contains(next) else { return nil }
    return snapshot.orderedExercises[next]
  }

  static func format(_ value: Double) -> String {
    value == value.rounded() ? String(Int(value)) : String(format: "%.1f", value)
  }
}
