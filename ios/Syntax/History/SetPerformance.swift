import Foundation

struct LoggedDistance: Equatable, Sendable {
  let text: String
  let meters: Double

  init?(_ text: String) {
    guard let meters = HistoryPace.meters(from: text), meters.isFinite, meters > 0 else {
      return nil
    }
    self.text = text
    self.meters = meters
  }

  init?(_ body: SetBodyView) {
    switch body {
    case .distance(let distance), .cardio(let distance, _, _): self.init(distance)
    case .load, .timed, .labeled: return nil
    }
  }
}

enum SetPerformance: Equatable, Sendable {
  case strength(ExerciseProgressionSet)
  case bodyweight(UInt32)
  case timed(Double)
  case distance(LoggedDistance)
  case loadedDistance(LoggedDistance, CardioLoadView)
  case cardio(LoggedDistance, seconds: Double)

  enum Kind: CaseIterable, Hashable, Sendable {
    case strength, bodyweight, timed, distance, loadedDistance, cardio
  }

  init?(_ set: SetRecord) {
    guard !set.warmup, let parsed = Self.parse(set) else { return nil }
    self = parsed
  }

  static func strengthBest(kilograms: Double, reps: UInt32) -> SetPerformance? {
    guard kilograms.isFinite, kilograms > 0, reps > 0 else { return nil }
    let estimate = HistoryPersonalRecords.estimatedOneRepMax(weight: kilograms, reps: reps)
    guard estimate.isFinite else { return nil }
    return .strength(
      ExerciseProgressionSet(
        weight: kilograms, reps: reps, unit: .kg, estimatedOneRepMax: estimate))
  }

  private static func parse(_ set: SetRecord) -> Self? {
    switch set.body {
    case .load: return loadPerformance(set)
    case .timed(let duration): return HistoryPace.durationSeconds(from: duration).map(Self.timed)
    case .distance: return LoggedDistance(set.body).map(Self.distance)
    case .cardio(_, let duration, let load):
      return cardioPerformance(body: set.body, duration: duration, load: load)
    case .labeled: return nil
    }
  }

  private static func loadPerformance(_ set: SetRecord) -> Self? {
    if case .load(_, .bodyweight, _, let reps) = set.body {
      return reps > 0 ? .bodyweight(reps) : nil
    }
    return ExerciseProgressionSet(set).map(Self.strength)
  }

  var kind: Kind {
    switch self {
    case .strength: .strength
    case .bodyweight: .bodyweight
    case .timed: .timed
    case .distance: .distance
    case .loadedDistance: .loadedDistance
    case .cardio: .cardio
    }
  }

  var pace: Double? {
    guard case .cardio(let distance, let seconds) = self, distance.meters >= 100 else {
      return nil
    }
    return seconds / (distance.meters / 1000)
  }

  var recordTitle: String {
    switch self {
    case .strength: "Best set"
    case .bodyweight: "Max Reps"
    case .timed: "Longest Hold"
    case .distance: "Longest Distance"
    case .loadedDistance: "Heaviest Load"
    case .cardio: pace == nil ? "Best Distance" : "Fastest Pace"
    }
  }

  func beats(_ prior: SetPerformance) -> Bool {
    switch (self, prior) {
    case (.strength(let set), .strength(let best)):
      return WorkoutWorkingLoad.beats(
        weight: set.kilograms, reps: set.reps, priorWeight: best.kilograms, priorReps: best.reps)
    case (.bodyweight(let reps), .bodyweight(let best)):
      return reps > best
    case (.timed(let seconds), .timed(let best)):
      return seconds > best
    case (.distance(let distance), .distance(let best)):
      return distance.meters > best.meters
    case (.loadedDistance(let distance, let load), .loadedDistance(let best, let priorLoad)):
      let difference = load.kilograms - priorLoad.kilograms
      return abs(difference) > 0.000_001 ? difference > 0 : distance.meters > best.meters
    case (.cardio(let distance, let seconds), .cardio(let best, let priorSeconds)):
      return beatsCardio(
        distance: distance, seconds: seconds, prior: prior, best: best, priorSeconds: priorSeconds)
    default:
      return false
    }
  }

  func display(unit: WeightUnit? = nil) -> String {
    switch self {
    case .strength(let set):
      if let unit {
        let amount = WorkoutWorkingLoad.display(set.kilograms, unit: unit)
        return "\(WeightText.format(amount)) \(unit.rawValue) × \(set.reps)"
      }
      return ExerciseProgressionText.setLine(set)
    case .bodyweight(let reps):
      return "BW × \(reps)"
    case .timed(let seconds):
      return Self.clock(seconds)
    case .distance(let distance):
      return distance.text
    case .loadedDistance(let distance, let load):
      let amount = unit.map { WorkoutWorkingLoad.display(load.kilograms, unit: $0) } ?? load.weight
      let label = unit?.rawValue ?? (load.unit == .lbs ? "lbs" : "kg")
      return "\(WeightText.format(amount)) \(label) × \(distance.text)"
    case .cardio(let distance, let seconds):
      let result = "\(distance.text) in \(Self.clock(seconds))"
      guard let pace else { return result }
      return "\(Self.clock(pace))/km · \(result)"
    }
  }

  static func clock(_ seconds: Double) -> String {
    guard let rounded = Int(exactly: seconds.rounded()), rounded >= 0 else { return "—" }
    return String(format: "%lld:%02lld", rounded / 60, rounded % 60)
  }

  private static func cardioPerformance(
    body: SetBodyView, duration: String, load: CardioLoadView?
  ) -> SetPerformance? {
    guard let distance = LoggedDistance(body) else { return nil }
    if let load, load.weight.isFinite, load.weight > 0 {
      return .loadedDistance(distance, load)
    }
    if let seconds = HistoryPace.durationSeconds(from: duration) {
      return .cardio(distance, seconds: seconds)
    }
    return .distance(distance)
  }

  private func beatsCardio(
    distance: LoggedDistance, seconds: Double, prior: SetPerformance,
    best: LoggedDistance, priorSeconds: Double
  ) -> Bool {
    switch (pace, prior.pace) {
    case (let pace?, let bestPace?): return bestPace - pace > 0.000_001
    case (_?, nil): return true
    case (nil, _?): return false
    case (nil, nil): return (distance.meters, -seconds) > (best.meters, -priorSeconds)
    }
  }
}

extension CardioLoadView {
  var kilograms: Double {
    WorkoutWorkingLoad.kilograms(weight, unit: unit == .lbs ? .lbs : .kg)
  }
}
