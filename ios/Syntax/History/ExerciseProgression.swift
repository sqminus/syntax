import Foundation

enum ExerciseProgressionMetric: String, CaseIterable, Identifiable, Sendable {
  case estimatedOneRepMax, maxWeight, volume
  case maxReps, totalReps, duration, distance, heaviestLoad, pace

  var id: String { rawValue }

  var title: String {
    switch self {
    case .estimatedOneRepMax: "e1RM"
    case .maxWeight: "Max Weight"
    case .volume: "Volume"
    case .maxReps: "Max Reps"
    case .totalReps: "Total Reps"
    case .duration: "Duration"
    case .distance: "Distance"
    case .heaviestLoad: "Heaviest Load"
    case .pace: "Pace"
    }
  }

  var isWeight: Bool {
    switch self {
    case .estimatedOneRepMax, .maxWeight, .volume, .heaviestLoad: true
    case .maxReps, .totalReps, .duration, .distance, .pace: false
    }
  }

  var usesClock: Bool { self == .duration || self == .pace }

  func improves(_ value: Double, over prior: Double) -> Bool {
    let change = self == .pace ? prior - value : value - prior
    return change > 0.000_001
  }
}

struct ExerciseProgressionSet: Equatable, Sendable {
  var weight: Double
  var reps: UInt32
  var unit: HistoryRecordUnit
  var estimatedOneRepMax: Double

  var kilograms: Double { WorkoutWorkingLoad.kilograms(weight, unit: unit.setUnit) }
  var estimatedKilograms: Double {
    WorkoutWorkingLoad.kilograms(estimatedOneRepMax, unit: unit.setUnit)
  }

  init?(_ set: SetRecord) {
    guard !set.warmup, case .load(let weight, let unit, _, let reps) = set.body,
      let weight, weight.isFinite, weight > 0, reps > 0,
      let recordUnit = HistoryRecordUnit(unit)
    else { return nil }
    let estimate = HistoryPersonalRecords.estimatedOneRepMax(weight: weight, reps: reps)
    guard estimate.isFinite else { return nil }
    self.weight = weight
    self.reps = reps
    self.unit = recordUnit
    estimatedOneRepMax = estimate
  }

  init(weight: Double, reps: UInt32, unit: HistoryRecordUnit, estimatedOneRepMax: Double) {
    self.weight = weight
    self.reps = reps
    self.unit = unit
    self.estimatedOneRepMax = estimatedOneRepMax
  }
}

struct ExerciseProgressionValue: Equatable, Sendable {
  var amount: Double
  var performance: SetPerformance?

  func improves(_ prior: Self, metric: ExerciseProgressionMetric) -> Bool {
    if metric == .heaviestLoad, let performance,
      let previous = prior.performance
    {
      return performance.beats(previous)
    }
    if metric == .distance, amount == prior.amount, case .cardio(_, let seconds)? = performance,
      case .cardio(_, let previousSeconds)? = prior.performance
    {
      return seconds < previousSeconds
    }
    return metric.improves(amount, over: prior.amount)
  }
}

struct ExerciseProgressionPoint: Equatable, Identifiable, Sendable {
  var day: String
  var date: Date
  var fileName: String?
  var metrics: [ExerciseProgressionMetric: ExerciseProgressionValue]
  var order = 0

  var id: String { "\(day)|\(fileName ?? "")|\(order)" }

  func value(_ metric: ExerciseProgressionMetric) -> Double? { metrics[metric]?.amount }
}

/// A session that beat every earlier session on one metric; the first session sets the baseline.
struct ExerciseBreakthrough: Equatable, Identifiable, Sendable {
  var point: ExerciseProgressionPoint
  var value: Double
  var delta: Double?

  var id: String { point.id }
}

enum ExerciseProgression {
  static func nearest(to date: Date, in points: [ExerciseProgressionPoint])
    -> ExerciseProgressionPoint?
  {
    points.min {
      abs($0.date.timeIntervalSince(date)) < abs($1.date.timeIntervalSince(date))
    }
  }

  static func points(
    in sessionsNewestFirst: [ExerciseHistoryLookup.IndexedSession],
    matching matches: (String) -> Bool,
    calendar: Calendar
  ) -> [ExerciseProgressionPoint] {
    var found: [ExerciseProgressionPoint] = []
    for session in sessionsNewestFirst.reversed() {
      guard let day = session.headingDay,
        let date = MuscleRecency.date(fromHeading: day, calendar: calendar)
      else { continue }
      let sets = session.exercises.filter { matches($0.name) }.flatMap(\.sets)
      guard var point = point(sets, day: day, date: date, fileName: session.fileName) else {
        continue
      }
      point.order = found.count
      found.append(point)
    }
    return found.sorted { ($0.day, $0.order) < ($1.day, $1.order) }
  }

  static func availableMetrics(in points: [ExerciseProgressionPoint]) -> [ExerciseProgressionMetric]
  {
    let available = Set(points.flatMap { $0.metrics.keys })
    return ExerciseProgressionMetric.allCases.filter { available.contains($0) }
  }

  static func breakthroughs(
    _ points: [ExerciseProgressionPoint], metric: ExerciseProgressionMetric
  ) -> [ExerciseBreakthrough] {
    var best: ExerciseProgressionValue?
    var found: [ExerciseBreakthrough] = []
    for point in points {
      guard let value = point.metrics[metric] else { continue }
      if let best, !value.improves(best, metric: metric) { continue }
      found.append(
        ExerciseBreakthrough(
          point: point, value: value.amount,
          delta: best.map { value.amount - $0.amount }))
      best = value
    }
    return found
  }

  static func point(
    _ sets: [SetRecord], day: String, date: Date, fileName: String?
  ) -> ExerciseProgressionPoint? {
    var metrics: [ExerciseProgressionMetric: ExerciseProgressionValue] = [:]
    for performance in sets.compactMap(SetPerformance.init) {
      add(performance, to: &metrics)
    }
    guard !metrics.isEmpty else { return nil }
    return ExerciseProgressionPoint(day: day, date: date, fileName: fileName, metrics: metrics)
  }

  private static func add(
    _ performance: SetPerformance,
    to metrics: inout [ExerciseProgressionMetric: ExerciseProgressionValue]
  ) {
    func best(_ metric: ExerciseProgressionMetric, _ amount: Double) {
      let value = ExerciseProgressionValue(amount: amount, performance: performance)
      if let prior = metrics[metric] {
        if metric == .maxWeight, let priorSet = prior.performance {
          guard performance.beats(priorSet) else { return }
        } else {
          guard value.improves(prior, metric: metric) else { return }
        }
      }
      metrics[metric] = value
    }

    func sum(_ metric: ExerciseProgressionMetric, _ amount: Double) {
      metrics[metric, default: ExerciseProgressionValue(amount: 0)].amount += amount
    }

    switch performance {
    case .strength(let set):
      best(.estimatedOneRepMax, set.estimatedKilograms)
      best(.maxWeight, set.kilograms)
      sum(.volume, set.kilograms * Double(set.reps))
    case .bodyweight(let reps):
      best(.maxReps, Double(reps))
      sum(.totalReps, Double(reps))
    case .timed(let seconds):
      best(.duration, seconds)
    case .distance(let distance), .cardio(let distance, _):
      best(.distance, distance.meters)
      if let pace = performance.pace { best(.pace, pace) }
    case .loadedDistance(_, let load):
      best(.heaviestLoad, load.kilograms)
    }
  }
}

enum ExerciseProgressionText {
  static func value(
    _ amount: Double, metric: ExerciseProgressionMetric, unit: WeightUnit
  ) -> String {
    let displayed = chartValue(amount, metric: metric, unit: unit)
    switch metric {
    case .estimatedOneRepMax, .maxWeight, .heaviestLoad:
      return "\(WeightText.format((displayed * 10).rounded() / 10)) \(unit.rawValue)"
    case .volume:
      return "\(WeightText.format(displayed.rounded(), grouped: true)) \(unit.rawValue)"
    case .maxReps, .totalReps:
      return "\(WeightText.format(amount, grouped: true)) reps"
    case .duration:
      return SetPerformance.clock(amount)
    case .distance:
      return "\(WeightText.format(amount, grouped: true)) m"
    case .pace:
      return "\(SetPerformance.clock(amount))/km"
    }
  }

  static func delta(
    _ amount: Double, metric: ExerciseProgressionMetric, unit: WeightUnit
  ) -> String {
    if amount == 0 && metric == .heaviestLoad { return "Farther" }
    if amount == 0 && metric == .distance { return "Faster" }
    let sign = amount < 0 ? "−" : "+"
    return "\(sign)\(value(abs(amount), metric: metric, unit: unit))"
  }

  static func setLine(_ set: ExerciseProgressionSet) -> String {
    "\(WeightText.format(set.weight)) \(set.unit.label) × \(set.reps)"
  }

  static func chartValue(
    _ amount: Double, metric: ExerciseProgressionMetric, unit: WeightUnit
  ) -> Double {
    metric.isWeight ? WorkoutWorkingLoad.display(amount, unit: unit) : amount
  }

  static func axisUnit(_ metric: ExerciseProgressionMetric, unit: WeightUnit) -> String {
    switch metric {
    case .estimatedOneRepMax, .maxWeight, .volume, .heaviestLoad: unit.rawValue
    case .maxReps, .totalReps: "reps"
    case .duration: "min:sec"
    case .distance: "m"
    case .pace: "min/km"
    }
  }
}

extension HistoryRecordUnit {
  var setUnit: SetUnitView { self == .lbs ? .lbs : .kg }
}
