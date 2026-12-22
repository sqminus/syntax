import Foundation

enum WatchSetMapping {
  static func spec(from set: WatchAddSet) -> SetSpec? {
    let spec: SetSpec?
    switch set.resolvedKind {
    case .bodyweight:
      spec = bodyweightSpec(set)
    case .load:
      spec = loadSpec(set)
    case .timed:
      spec = timedSpec(set)
    case .distance:
      spec = distanceSpec(set)
    }
    guard let spec, FocusLoggedLine.markdown(for: spec) != nil else { return nil }
    return spec
  }

  static func snapshotFields(
    exercise: ExerciseRecord, draft: SetEntryDraft, last: SetRecord?
  ) -> WatchExerciseSnapshotValues {
    if let last {
      return values(from: last, exercise: exercise)
    }
    if let spec = draft.spec() {
      return values(from: spec, exercise: exercise, draft: draft)
    }
    return values(from: draft, exercise: exercise)
  }

  private static func bodyweightSpec(_ set: WatchAddSet) -> SetSpec? {
    guard let reps = positiveReps(set.reps) else { return nil }
    return SetSpec(
      weight: nil, unit: nil, bodyweight: true, reps: reps, rpe: nil, warmup: false, note: nil,
      duration: nil, distance: nil)
  }

  private static func loadSpec(_ set: WatchAddSet) -> SetSpec? {
    guard let reps = positiveReps(set.reps), let weight = set.weight, weight.isFinite, weight >= 0,
      let unit = set.weightUnit.mass
    else { return nil }
    return SetSpec(
      weight: weight, unit: unit, bodyweight: false, reps: reps, rpe: nil, warmup: false, note: nil,
      duration: nil, distance: nil)
  }

  private static func timedSpec(_ set: WatchAddSet) -> SetSpec? {
    guard let duration = durationText(set) else { return nil }
    return SetSpec(
      weight: nil, unit: nil, bodyweight: false, reps: nil, rpe: nil, warmup: false, note: nil,
      duration: duration, distance: nil)
  }

  private static func distanceSpec(_ set: WatchAddSet) -> SetSpec? {
    guard let distance = distanceText(set) else { return nil }
    var duration = durationText(set)
    let load = loadedWeight(set)
    if load != nil, duration == nil { duration = "0:00" }
    return SetSpec(
      weight: load?.weight, unit: load?.unit, bodyweight: false, reps: nil, rpe: nil, warmup: false,
      note: nil, duration: duration, distance: distance)
  }

  private static func durationText(_ set: WatchAddSet) -> String? {
    if let duration = trimmed(set.duration) {
      let normalized = SetEntryDraft.normalizeDuration(duration)
      return FocusLoggedLine.isDuration(normalized) ? normalized : nil
    }
    guard let seconds = set.durationSeconds, seconds > 0 else { return nil }
    return WatchDurationText.format(seconds: seconds)
  }

  private static func distanceText(_ set: WatchAddSet) -> String? {
    if let distance = trimmed(set.distance) {
      return FocusLoggedLine.canonicalDistance(distance)
        ?? DistanceUnit.parsed(from: distance).map {
          SetEntryDraft.withDefaultDistanceUnit(
            DistanceUnit.strippingUnit(from: distance), unit: $0)
        }.flatMap(FocusLoggedLine.canonicalDistance)
    }
    guard let value = set.distanceValue, value.isFinite, value > 0 else { return nil }
    let unit = set.distanceUnit ?? .km
    return FocusLoggedLine.canonicalDistance(WatchDistanceText.format(value, unit: unit))
  }

  private static func loadedWeight(_ set: WatchAddSet) -> (weight: Double, unit: MassUnitSpec)? {
    guard let weight = set.weight, weight.isFinite, weight >= 0, let unit = set.weightUnit.mass
    else { return nil }
    return (weight, unit)
  }

  private static func positiveReps(_ reps: Int?) -> UInt32? {
    guard let reps, reps > 0 else { return nil }
    return UInt32(exactly: reps)
  }

  private static func isCatalogBodyweight(_ exercise: ExerciseRecord) -> Bool {
    ExerciseCatalog.entry(named: exercise.name)?.trackingMode == "bodyweight"
  }

  private static func trimmed(_ text: String?) -> String? {
    guard let text else { return nil }
    let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
    return value.isEmpty ? nil : value
  }

  private static func values(from set: SetRecord, exercise: ExerciseRecord)
    -> WatchExerciseSnapshotValues
  {
    switch set.body {
    case .load(let weight, let unit, _, let reps):
      return loadValues(weight: weight, unit: unit, reps: Int(reps))
    case .timed(let duration):
      return timedValues(duration)
    case .distance(let distance):
      return distanceValues(distance: distance, duration: nil, load: nil, exercise: exercise)
    case .cardio(let distance, let duration, let load):
      return distanceValues(
        distance: distance, duration: duration == "0:00" ? nil : duration, load: load,
        exercise: exercise)
    case .labeled:
      return WatchExerciseSnapshotValues(kind: .load, weightUnit: .kg)
    }
  }

  private static func values(from spec: SetSpec, exercise: ExerciseRecord, draft: SetEntryDraft)
    -> WatchExerciseSnapshotValues
  {
    if spec.bodyweight {
      return WatchExerciseSnapshotValues(
        kind: .bodyweight, weightUnit: .bw, reps: spec.reps.map(Int.init))
    }
    if spec.distance != nil || spec.duration != nil {
      if spec.distance == nil, let duration = spec.duration {
        return timedValues(duration)
      }
      return distanceValues(
        distance: spec.distance, duration: spec.duration == "0:00" ? nil : spec.duration,
        load: spec.weight.flatMap { weight in
          spec.unit.map { CardioLoadView(weight: weight, unit: $0 == .lbs ? .lbs : .kg) }
        },
        exercise: exercise)
    }
    return WatchExerciseSnapshotValues(
      kind: .load, weight: spec.weight, weightUnit: WatchWeightUnit(spec.unit ?? draft.unit),
      reps: spec.reps.map(Int.init))
  }

  private static func values(from draft: SetEntryDraft, exercise: ExerciseRecord)
    -> WatchExerciseSnapshotValues
  {
    let mode = FocusExerciseKind.defaultLoggingMode(for: exercise)
    switch mode {
    case .timed:
      let seconds = WatchDurationText.seconds(from: draft.duration) ?? 60
      let duration =
        draft.duration.isEmpty ? WatchDurationText.format(seconds: seconds) : draft.duration
      return timedValues(duration)
    case .distTime, .loadDist:
      let unit = WatchDistanceUnit(rawValue: draft.distanceUnit.rawValue) ?? .km
      let value =
        Double(DistanceUnit.strippingUnit(from: draft.distance))
        ?? (unit == .m ? 100 : 1)
      let distance =
        draft.distance.isEmpty ? WatchDistanceText.format(value, unit: unit) : draft.distance
      let load: CardioLoadView? = {
        guard mode == .loadDist, let weight = Double(draft.load) else { return nil }
        return CardioLoadView(weight: weight, unit: draft.unit == .lbs ? .lbs : .kg)
      }()
      return distanceValues(
        distance: distance, duration: draft.duration.isEmpty ? nil : draft.duration, load: load,
        exercise: exercise)
    case .loadReps:
      if draft.bodyweight || isCatalogBodyweight(exercise) {
        return WatchExerciseSnapshotValues(
          kind: .bodyweight, weightUnit: .bw, reps: Int(draft.reps))
      }
      return WatchExerciseSnapshotValues(
        kind: .load, weight: Double(draft.weight),
        weightUnit: WatchWeightUnit(draft.unit), reps: Int(draft.reps))
    }
  }

  private static func loadValues(weight: Double?, unit: SetUnitView, reps: Int)
    -> WatchExerciseSnapshotValues
  {
    switch unit {
    case .kg:
      WatchExerciseSnapshotValues(kind: .load, weight: weight, weightUnit: .kg, reps: reps)
    case .lbs:
      WatchExerciseSnapshotValues(kind: .load, weight: weight, weightUnit: .lbs, reps: reps)
    case .bodyweight:
      WatchExerciseSnapshotValues(kind: .bodyweight, weightUnit: .bw, reps: reps)
    }
  }

  private static func timedValues(_ duration: String) -> WatchExerciseSnapshotValues {
    let normalized = SetEntryDraft.normalizeDuration(duration)
    return WatchExerciseSnapshotValues(
      kind: .timed, weightUnit: .kg, duration: normalized,
      durationSeconds: WatchDurationText.seconds(from: normalized))
  }

  private static func distanceValues(
    distance: String?, duration: String?, load: CardioLoadView?, exercise: ExerciseRecord
  ) -> WatchExerciseSnapshotValues {
    let parsed = distance.flatMap(WatchDistanceText.parse)
    let unit =
      parsed?.unit
      ?? WatchDistanceUnit(rawValue: FocusExerciseKind.defaultDistanceUnit(for: exercise).rawValue)
    let durationText = duration.map(SetEntryDraft.normalizeDuration)
    return WatchExerciseSnapshotValues(
      kind: .distance,
      weight: load?.weight,
      weightUnit: load.map { $0.unit == .lbs ? .lbs : .kg } ?? .kg,
      duration: durationText,
      durationSeconds: durationText.flatMap(WatchDurationText.seconds(from:)),
      distance: distance.flatMap(FocusLoggedLine.canonicalDistance) ?? distance,
      distanceValue: parsed?.value,
      distanceUnit: unit)
  }
}

struct WatchExerciseSnapshotValues {
  var kind: WatchExerciseKind
  var weight: Double? = nil
  var weightUnit: WatchWeightUnit
  var reps: Int? = nil
  var duration: String? = nil
  var durationSeconds: Int? = nil
  var distance: String? = nil
  var distanceValue: Double? = nil
  var distanceUnit: WatchDistanceUnit? = nil
}
