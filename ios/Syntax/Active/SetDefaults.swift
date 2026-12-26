import Foundation

enum PreviousSetsError: Error, Equatable {
  case emptyName
  case occurrenceZero
}

struct ExerciseDefaults: Equatable {
  var weight: Double?
  var reps: UInt32?
  var unit: MassUnitSpec = .kg
  var bodyweight = false
}

struct SetDefaults: Equatable {
  var globalTargetSetCount: Int = 4
  var targetSetCounts: [UInt32: Int] = [:]
  var exerciseTargets: [UInt32: ExerciseTarget] = [:]
  var loggingModes: [UInt32: ExerciseLoggingMode] = [:]
  var distanceUnits: [UInt32: DistanceUnit] = [:]
  var remembered: [String: ExerciseDefaults] = [:]
  var workoutsNewestFirst: [[ExerciseRecord]] = [] {
    didSet { indexedPrevious = nil }
  }
  var indexedPrevious: PreviousExerciseSets?
  var rememberedStore = RememberedDefaultsStore()

  func configEquals(_ other: SetDefaults) -> Bool {
    globalTargetSetCount == other.globalTargetSetCount
      && targetSetCounts == other.targetSetCounts
      && exerciseTargets == other.exerciseTargets
      && loggingModes == other.loggingModes
      && distanceUnits == other.distanceUnits
      && remembered == other.remembered
  }

  mutating func applyConfig(from other: SetDefaults) {
    globalTargetSetCount = other.globalTargetSetCount
    targetSetCounts = other.targetSetCounts
    exerciseTargets = other.exerciseTargets
    loggingModes = other.loggingModes
    distanceUnits = other.distanceUnits
    remembered = other.remembered
  }

  mutating func read(history: ExerciseHistoryIndex, rememberedStore: RememberedDefaultsStore) {
    workoutsNewestFirst = history.workoutsNewestFirst
    indexedPrevious = history.previousSets
    self.rememberedStore = rememberedStore
  }

  static func previousSets(
    workoutsNewestFirst: [[ExerciseRecord]],
    exerciseName: String,
    occurrence: Int
  ) -> Result<[SetRecord], PreviousSetsError> {
    guard !exerciseName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
      return .failure(.emptyName)
    }
    guard occurrence > 0 else { return .failure(.occurrenceZero) }
    return .success(
      ExerciseHistoryLookup.previousSessionSets(
        in: workoutsNewestFirst, exerciseName: exerciseName, occurrence: occurrence))
  }

  func targetCount(for index: UInt32) -> Int {
    targetSetCounts[index] ?? globalTargetSetCount
  }

  mutating func addTargetSet(for index: UInt32) {
    targetSetCounts[index] = targetCount(for: index) + 1
  }

  mutating func setTarget(_ text: String, for index: UInt32) {
    let target = ExerciseTarget(text)
    exerciseTargets[index] = target
    targetSetCounts[index] = target.prescription?.setCount
  }

  mutating func removeExercise(at index: UInt32) {
    targetSetCounts = shiftingAfterRemoval(targetSetCounts, at: index)
    exerciseTargets = shiftingAfterRemoval(exerciseTargets, at: index)
    loggingModes = shiftingAfterRemoval(loggingModes, at: index)
    distanceUnits = shiftingAfterRemoval(distanceUnits, at: index)
  }

  private func shiftingAfterRemoval<Value>(
    _ values: [UInt32: Value], at index: UInt32
  ) -> [UInt32: Value] {
    Dictionary(
      uniqueKeysWithValues: values.compactMap { key, value in
        guard key != index else { return nil }
        return (key > index ? key - 1 : key, value)
      })
  }

  func previousWorkingSets(for exercise: ExerciseRecord, occurrence: Int) -> [SetRecord] {
    if let indexedPrevious {
      return indexedPrevious.sets(for: exercise.name, occurrence: occurrence)
    }
    return ExerciseHistoryLookup.previousSessionSets(
      in: workoutsNewestFirst, exerciseName: exercise.name, occurrence: occurrence)
  }

  func values(
    for exercise: ExerciseRecord,
    in current: [ExerciseRecord],
    setNumber: Int = 1
  ) -> ExerciseDefaults {
    values(
      for: exercise, occurrence: ExerciseHistoryLookup.occurrence(of: exercise, in: current),
      setNumber: setNumber)
  }

  func values(
    for exercise: ExerciseRecord, occurrence: Int, setNumber: Int
  ) -> ExerciseDefaults {
    if let logged = exercise.sets.reversed().lazy.compactMap(Self.values).first {
      return logged
    }
    let name = exercise.name.lowercased()
    let past = previousWorkingSets(for: exercise, occurrence: occurrence).compactMap(Self.values)
    let fallback =
      Self.corresponding(past, setNumber: setNumber)
      ?? remembered[name]
      ?? rememberedStore.value(for: name)
      ?? ExerciseDefaults(unit: WeightUnit.preferred().mass)
    let prescription = prescription(for: exercise, setNumber: setNumber)
    return prescription?.values(using: fallback) ?? fallback
  }

  func prescription(for exercise: ExerciseRecord, setNumber: Int) -> SetPrescription? {
    guard let plan = exerciseTargets[exercise.index]?.prescription, setNumber <= plan.setCount
    else { return nil }
    if let mode = loggingModes[exercise.index], mode != (plan.loggingMode ?? .loadReps) {
      return nil
    }
    return plan
  }

  func loggingModeOverride(for exercise: ExerciseRecord) -> ExerciseLoggingMode? {
    loggingModes[exercise.index] ?? exerciseTargets[exercise.index]?.prescription?.loggingMode
  }

  func distanceUnit(for exercise: ExerciseRecord) -> DistanceUnit {
    distanceUnits[exercise.index] ?? exerciseTargets[exercise.index]?.prescription?.distanceUnit
      ?? FocusExerciseKind.defaultDistanceUnit(for: exercise)
  }

  func prefilled(
    _ draft: SetEntryDraft,
    for index: UInt32,
    in exercises: [ExerciseRecord]
  ) -> SetEntryDraft {
    var result = draft
    result.exerciseIndex = index
    guard let exercise = exercises.first(where: { $0.index == index }) else { return result }
    let occurrence = ExerciseHistoryLookup.occurrence(of: exercise, in: exercises)
    if let mode = loggingModeOverride(for: exercise), mode != .loadReps {
      return entryDraft(for: exercise, occurrence: occurrence, at: exercise.sets.count)
    }
    let number = ExerciseHistoryLookup.workingSetNumber(at: exercise.sets.count, in: exercise)
    result.kind = .load
    return loadDraft(result, for: exercise, occurrence: occurrence, setNumber: number)
  }

  func entryDraft(
    for exercise: ExerciseRecord, occurrence: Int, at index: Int,
    warmupAt: (Int) -> Bool = { _ in false }
  ) -> SetEntryDraft {
    let number = ExerciseHistoryLookup.workingSetNumber(at: index, in: exercise, warmupAt: warmupAt)
    let mode =
      loggingModeOverride(for: exercise) ?? FocusExerciseKind.defaultLoggingMode(for: exercise)
    let unit = distanceUnit(for: exercise)
    var draft = SetEntryDraft(exerciseIndex: exercise.index, distanceUnit: unit)
    if mode == .loadReps {
      return loadDraft(draft, for: exercise, occurrence: occurrence, setNumber: number)
    }
    let past = previousWorkingSets(for: exercise, occurrence: occurrence)
    draft =
      StaticSetPrefill.draft(
        for: exercise, at: index, previousSessionSets: past, mode: mode) ?? draft
    draft = draft.preparedForEntry(
      cardio: mode == .distTime, timed: mode == .timed, loadedDistance: mode == .loadDist)
    if exercise.sets.allSatisfy(\.warmup),
      let plan = prescription(for: exercise, setNumber: number), plan.loggingMode != nil
    {
      plan.prefill(&draft, distanceUnit: unit)
    }
    return draft
  }

  private func loadDraft(
    _ draft: SetEntryDraft, for exercise: ExerciseRecord, occurrence: Int, setNumber: Int
  ) -> SetEntryDraft {
    let selected = values(for: exercise, occurrence: occurrence, setNumber: setNumber)
    var draft = draft
    draft.bodyweight = selected.bodyweight
    draft.unit = selected.unit
    draft.weight = selected.bodyweight ? "" : selected.weight.map(SetEntryDraft.display) ?? ""
    draft.reps = selected.reps.map(String.init) ?? ""
    return draft
  }

  mutating func record(_ mutation: WorkoutCommand, in exercises: [ExerciseRecord]) {
    let captured: (UInt32, SetSpec)
    switch mutation {
    case .addSet(let index, let spec):
      captured = (index, spec)
    case .editSet(let index, _, let spec):
      captured = (index, spec)
    default:
      return
    }
    guard let exercise = exercises.first(where: { $0.index == captured.0 }) else { return }
    let spec = captured.1
    guard !spec.warmup, spec.distance == nil, spec.duration == nil else { return }
    let value = ExerciseDefaults(
      weight: spec.bodyweight ? nil : spec.weight,
      reps: spec.reps,
      unit: spec.unit ?? .kg,
      bodyweight: spec.bodyweight
    )
    remembered[exercise.name.lowercased()] = value
    rememberedStore.save(value, for: exercise.name)
  }

  private static func corresponding(_ sets: [ExerciseDefaults], setNumber: Int) -> ExerciseDefaults?
  {
    guard !sets.isEmpty, setNumber > 0 else { return nil }
    if setNumber <= sets.count {
      return sets[setNumber - 1]
    }
    return sets.last
  }

  private static func values(from set: SetRecord?) -> ExerciseDefaults? {
    guard let set, !set.warmup, case .load(let weight, let unit, _, let reps) = set.body else {
      return nil
    }
    switch unit {
    case .kg:
      return ExerciseDefaults(weight: weight, reps: reps, unit: .kg)
    case .lbs:
      return ExerciseDefaults(weight: weight, reps: reps, unit: .lbs)
    case .bodyweight:
      return ExerciseDefaults(weight: nil, reps: reps, bodyweight: true)
    }
  }
}
