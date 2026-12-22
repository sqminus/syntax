import Foundation

struct PersonalRecordMoment: Equatable, Sendable {
  var delta: String
}

extension PersonalRecordCheck {
  /// Live cue for the set just logged: history rules, then prior sets this session.
  static func moment(
    afterLogging sets: [SetRecord], against bests: ExerciseBests?, unit: WeightUnit
  ) -> PersonalRecordMoment? {
    guard latestIsRecord(in: sets, against: bests), let bests,
      let latestSet = sets.last, let latest = SetPerformance(latestSet),
      beatsPriorSession(latest, in: sets.dropLast()),
      let prior = baseline(for: latest, history: bests, priorSets: sets.dropLast()),
      let delta = PersonalRecordDelta.line(
        latest: latest, prior: prior, logged: latestSet, unit: unit)
    else { return nil }
    return PersonalRecordMoment(delta: delta)
  }

  static func beatsPriorSession(
    _ latest: SetPerformance, in priorSets: ArraySlice<SetRecord>
  ) -> Bool {
    guard let champion = champion(in: priorSets, kind: latest.kind) else { return true }
    return latest.beats(champion)
  }

  static func champion(in sets: ArraySlice<SetRecord>, kind: SetPerformance.Kind) -> SetPerformance?
  {
    sets.compactMap(SetPerformance.init).filter { $0.kind == kind }.reduce(nil) { best, next in
      guard let best else { return next }
      return next.beats(best) ? next : best
    }
  }

  static func baseline(
    for latest: SetPerformance, history: ExerciseBests, priorSets: ArraySlice<SetRecord>
  ) -> SetPerformance? {
    let session = champion(in: priorSets, kind: latest.kind)
    let recorded = history.bestPerformance(for: latest.kind)
    switch (recorded, session) {
    case (let recorded?, let session?):
      return session.beats(recorded) ? session : recorded
    case (let recorded?, nil):
      return recorded
    case (nil, let session?):
      return session
    case (nil, nil):
      return nil
    }
  }
}

enum PersonalRecordDelta {
  static func line(
    latest: SetPerformance, prior: SetPerformance, logged: SetRecord, unit: WeightUnit
  ) -> String? {
    switch (latest, prior) {
    case (.strength(let set), .strength(let best)):
      return strength(set, versus: best, logged: logged, unit: unit)
    case (.bodyweight(let reps), .bodyweight(let best)):
      return reps > best ? "+\(reps - best) reps vs best" : nil
    case (.timed(let seconds), .timed(let best)):
      return clockDelta(seconds - best)
    case (.distance(let distance), .distance(let best)):
      return metersDelta(distance.meters - best.meters)
    case (.loadedDistance(let distance, let load), .loadedDistance(let best, let priorLoad)):
      return loadedDistance(distance, load: load, versus: best, priorLoad: priorLoad, unit: unit)
    case (.cardio(let distance, let seconds), .cardio(let best, let priorSeconds)):
      return cardio(
        distance: distance, seconds: seconds, prior: latest, best: best, priorSeconds: priorSeconds)
    default:
      return nil
    }
  }

  private static func strength(
    _ set: ExerciseProgressionSet, versus best: ExerciseProgressionSet, logged: SetRecord,
    unit: WeightUnit
  ) -> String? {
    let displayUnit = loggedUnit(logged) ?? unit
    let gain = set.kilograms - best.kilograms
    if gain > 0.000_001 {
      let amount = WorkoutWorkingLoad.display(gain, unit: displayUnit)
      return "+\(WeightText.format(amount)) \(displayUnit.rawValue) vs best"
    }
    guard set.reps > best.reps else { return nil }
    return "+\(set.reps - best.reps) reps vs best"
  }

  private static func loggedUnit(_ set: SetRecord) -> WeightUnit? {
    guard case .load(_, let unit, _, _) = set.body else { return nil }
    switch unit {
    case .kg: return .kilograms
    case .lbs: return .pounds
    case .bodyweight: return nil
    }
  }

  private static func loadedDistance(
    _ distance: LoggedDistance, load: CardioLoadView, versus best: LoggedDistance,
    priorLoad: CardioLoadView, unit: WeightUnit
  ) -> String? {
    let gain = load.kilograms - priorLoad.kilograms
    if abs(gain) > 0.000_001, gain > 0 {
      let amount = WorkoutWorkingLoad.display(gain, unit: unit)
      return "+\(WeightText.format(amount)) \(unit.rawValue) vs best"
    }
    return metersDelta(distance.meters - best.meters)
  }

  private static func cardio(
    distance: LoggedDistance, seconds: Double, prior: SetPerformance, best: LoggedDistance,
    priorSeconds: Double
  ) -> String? {
    switch (prior.pace, pace(distance: best, seconds: priorSeconds)) {
    case (let pace?, let bestPace?):
      let gain = bestPace - pace
      guard gain > 0.000_001 else { return nil }
      return "−\(SetPerformance.clock(gain))/km vs best"
    default:
      if distance.meters - best.meters > 0.000_001 {
        return metersDelta(distance.meters - best.meters)
      }
      return clockDelta(priorSeconds - seconds)
    }
  }

  private static func pace(distance: LoggedDistance, seconds: Double) -> Double? {
    guard distance.meters >= 100 else { return nil }
    return seconds / (distance.meters / 1000)
  }

  private static func metersDelta(_ meters: Double) -> String? {
    guard meters > 0.000_001 else { return nil }
    return "+\(WeightText.format(meters, grouped: true)) m vs best"
  }

  private static func clockDelta(_ seconds: Double) -> String? {
    guard seconds > 0.000_001 else { return nil }
    if seconds < 60 { return "+\(WeightText.format(seconds))s vs best" }
    return "+\(SetPerformance.clock(seconds)) vs best"
  }
}

struct PRMomentState: Equatable {
  private(set) var flashing = false
  private(set) var generation = 0
  private var seenExercise: UInt32?
  private var seenCount: Int?

  var isActive: Bool { flashing }

  mutating func sync(
    exercise: UInt32, sets: [SetRecord], bests: ExerciseBests?, unit: WeightUnit
  ) -> Bool {
    if seenExercise != exercise {
      seenExercise = exercise
      seenCount = sets.count
      clear()
      return false
    }
    let count = sets.count
    let previous = seenCount
    seenCount = count
    guard let previous else { return false }
    if count < previous {
      clear()
      return false
    }
    if count == previous {
      if isActive, PersonalRecordCheck.moment(afterLogging: sets, against: bests, unit: unit) == nil
      {
        clear()
      }
      return false
    }
    guard PersonalRecordCheck.moment(afterLogging: sets, against: bests, unit: unit) != nil
    else {
      clear()
      return false
    }
    generation += 1
    flashing = true
    return true
  }

  mutating func endFlash(generation: Int) {
    guard generation == self.generation else { return }
    flashing = false
  }

  mutating func clear() {
    flashing = false
  }
}
