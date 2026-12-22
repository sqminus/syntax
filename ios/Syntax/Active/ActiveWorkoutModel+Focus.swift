import Foundation

extension ActiveWorkoutModel {
  var currentExercise: ExerciseRecord? {
    let exercises = document?.exercises ?? []
    return exercises.first { $0.index == draft.exerciseIndex } ?? exercises.first
  }

  @discardableResult
  func applyFocusCommand(_ command: WorkoutCommand) async -> Bool {
    guard canLogSet else { return false }
    switch command {
    case .addSet(let exerciseIndex, let spec):
      cancelEdit()
      draft = SetEntryDraft(spec: spec, exerciseIndex: exerciseIndex)
      await logSet()
      return acknowledgement.isSaved
    case .editSet(let exerciseIndex, let setIndex, let spec):
      guard let located = focusSet(exerciseIndex: exerciseIndex, setIndex: setIndex) else {
        acknowledgement = failed(nil, EditCopy.notSaved)
        return false
      }
      beginEdit(exercise: located.exercise, set: located.set)
      draft = SetEntryDraft(spec: spec, exerciseIndex: exerciseIndex)
      await logSet()
      return acknowledgement.isSaved
    case .deleteSet(let exerciseIndex, let setIndex):
      await deleteSet(exerciseIndex: exerciseIndex, setIndex: setIndex)
      return acknowledgement.isSaved
    default:
      return false
    }
  }

  func bindFocusDrafts(_ focus: ExerciseFocusModel) {
    focus.onChange = { [weak self, weak focus] in
      guard let self, let focus else { return }
      let exercise = focus.exercise
      guard
        document?.exercises.contains(where: {
          $0.index == exercise.index && $0.name == exercise.name
        }) == true
      else { return }
      let defaultsChanged = setDefaults != focus.defaults
      setDefaults = focus.defaults
      let pending = focus.overlays.filter { $0.key >= exercise.sets.count }
      if defaultsChanged { objectWillChange.send() }
      guard let session, defaultsChanged || session.drafts(for: exercise.index) != pending
      else { return }
      session.setDrafts(pending, for: exercise.index)
      saveSession()
    }
  }

  func setLoggingMode(_ mode: ExerciseLoggingMode, for exerciseIndex: UInt32) {
    setDefaults.loggingModes[exerciseIndex] = mode
    saveSession()
    objectWillChange.send()
  }

  func loggingMode(for exercise: ExerciseRecord) -> ExerciseLoggingMode {
    setDefaults.loggingModeOverride(for: exercise)
      ?? FocusExerciseKind.defaultLoggingMode(for: exercise)
  }

  private func focusSet(exerciseIndex: UInt32, setIndex: UInt32) -> (
    exercise: ExerciseRecord, set: SetRecord
  )? {
    guard let exercise = document?.exercises.first(where: { $0.index == exerciseIndex }),
      let set = exercise.sets.first(where: { $0.index == setIndex })
    else { return nil }
    return (exercise, set)
  }
}

extension SetEntryDraft {
  init(spec: SetSpec, exerciseIndex: UInt32) {
    self.init()
    self.exerciseIndex = exerciseIndex
    warmup = spec.warmup
    note = spec.note ?? ""
    if let rpe = spec.rpe { self.rpe = Self.display(rpe) }
    if spec.distance != nil || spec.duration != nil {
      applyDistance(spec)
    } else {
      applyLoad(spec)
    }
  }

  private mutating func applyDistance(_ spec: SetSpec) {
    kind = .distance
    distance = spec.distance ?? ""
    if let parsed = spec.distance.flatMap(DistanceUnit.parsed(from:)) {
      distanceUnit = parsed
    }
    duration = spec.duration ?? ""
    guard let weight = spec.weight else { return }
    load = Self.display(weight)
    if let unit = spec.unit { self.unit = unit }
    if duration == "0:00" { duration = "" }
  }

  private mutating func applyLoad(_ spec: SetSpec) {
    kind = .load
    bodyweight = spec.bodyweight
    if let unit = spec.unit { self.unit = unit }
    if let weight = spec.weight { self.weight = Self.display(weight) }
    if let reps = spec.reps { self.reps = String(reps) }
  }
}

enum FocusExerciseKind {
  // The focus model is built without the vault. The card copies exercises.json
  // here once it can read that file.
  static var customCatalog: [CatalogExercise] = []

  /// Uses the stored per-exercise target, then the cardio/timed tier, then the
  /// user's global default. Hardcoding an empty target and 4 would ignore both.
  static func targetSetCount(
    for exercise: ExerciseRecord,
    defaults: SetDefaults,
    custom: [CatalogExercise] = customCatalog
  ) -> Int {
    WorkoutMath.targetSetCount(
      exerciseTarget: defaults.targetSetCounts[exercise.index],
      isCardio: isCardio(exercise, custom: custom),
      isTimedOnly: isTimedOnly(exercise, custom: custom),
      userDefault: defaults.globalTargetSetCount
    )
  }

  static func kind(
    of exercise: ExerciseRecord,
    catalog: [CatalogExercise] = ExerciseCatalog.bundled,
    custom: [CatalogExercise] = customCatalog
  ) -> ExerciseKind {
    kind(named: exercise.name, catalog: catalog, custom: custom)
  }

  static func kind(
    named name: String,
    catalog: [CatalogExercise],
    custom: [CatalogExercise]
  ) -> ExerciseKind {
    let key = normalize(name)
    if let match = catalog.first(where: { normalize($0.name) == key }) {
      return match.type
    }
    if let match = custom.first(where: { normalize($0.name) == key }) {
      return match.type
    }
    if catalog.contains(where: { $0.type == .timed && $0.aliases.contains { normalize($0) == key } }
    ) {
      return .timed
    }
    return .strength
  }

  static func isLoadedDistance(
    _ exercise: ExerciseRecord, custom: [CatalogExercise] = customCatalog
  ) -> Bool {
    if hasLoadedCardioSet(exercise) { return true }
    return ExerciseDistanceConfig.isLoadedDistance(named: exercise.name)
  }

  static func defaultLoggingMode(
    for exercise: ExerciseRecord, custom: [CatalogExercise] = customCatalog
  ) -> ExerciseLoggingMode {
    if isLoadedDistance(exercise, custom: custom) { return .loadDist }
    if isCardio(exercise, custom: custom) { return .distTime }
    if isTimedOnly(exercise, custom: custom) { return .timed }
    return .loadReps
  }

  static func defaultDistanceUnit(for exercise: ExerciseRecord) -> DistanceUnit {
    if let last = exercise.sets.last {
      switch last.body {
      case .distance(let d), .cardio(let d, _, _):
        if let parsed = DistanceUnit.parsed(from: d) { return parsed }
      default: break
      }
    }
    return DistanceUnit.defaultUnit(for: exercise.name)
  }

  static func isCardio(
    _ exercise: ExerciseRecord, custom: [CatalogExercise] = customCatalog
  ) -> Bool {
    // A logged distance × time line still counts when the name is not cardio
    // in the catalog. The type field is what decides a row that has no sets.
    kind(of: exercise, custom: custom) == .cardio || hasCardioSet(exercise)
      || hasDistanceSet(exercise)
  }

  static func isTimedOnly(
    _ exercise: ExerciseRecord, custom: [CatalogExercise] = customCatalog
  ) -> Bool {
    kind(of: exercise, custom: custom) == .timed || hasTimedSet(exercise)
  }

  private static func hasLoadedCardioSet(_ exercise: ExerciseRecord) -> Bool {
    exercise.sets.contains { set in
      if case .cardio(_, _, let load) = set.body, load != nil { return true }
      return false
    }
  }

  private static func hasCardioSet(_ exercise: ExerciseRecord) -> Bool {
    exercise.sets.contains { set in
      if case .cardio = set.body { return true }
      return false
    }
  }

  private static func hasDistanceSet(_ exercise: ExerciseRecord) -> Bool {
    exercise.sets.contains { set in
      if case .distance = set.body { return true }
      return false
    }
  }

  private static func hasTimedSet(_ exercise: ExerciseRecord) -> Bool {
    exercise.sets.contains { set in
      if case .timed = set.body { return true }
      return false
    }
  }

  private static func normalize(_ name: String) -> String {
    name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
  }
}

extension ActiveWorkoutModel {
  func logPrefilledSet(_ prefill: SetEntryDraft) async {
    guard let spec = prefill.spec() else { return }
    selectExercise(prefill.exerciseIndex)
    await applyFocusCommand(.addSet(exerciseIndex: prefill.exerciseIndex, draft: spec))
  }
}
