import Foundation

struct SummaryStats: Equatable {
  struct ExerciseLine: Equatable {
    var index: UInt32
    var name: String
    var sets: String
  }

  struct Tile: Equatable {
    var label: String
    var value: String
  }

  var line: String
  var tiles: [Tile] = []
  var exercises: [ExerciseLine]

  static func make(
    exercises: [ExerciseRecord], duration: String, unit: WeightUnit = .kilograms
  ) -> SummaryStats {
    let totals = measure(exercises, unit: unit)
    return SummaryStats(
      line: statsLine(duration: duration, totals: totals, unit: unit),
      tiles: statTiles(duration: duration, totals: totals, unit: unit),
      exercises: exercises.map(exerciseLine)
    )
  }
}

private struct SetTotals {
  var sets = 0
  var reps = 0
  var volume = 0.0
  var distance = 0.0

  mutating func add(_ set: SetRecord, in unit: WeightUnit) {
    guard !set.warmup else { return }
    sets += 1
    switch set.body {
    case .load(_, _, _, let count):
      reps += Int(count)
      volume += WorkoutWorkingLoad.display(WorkoutWorkingLoad.volume(set), unit: unit)
    case .distance(let length), .cardio(let length, _, _):
      distance += HistoryPace.kilometers(from: length) ?? 0
    default:
      break
    }
  }
}

private func measure(_ exercises: [ExerciseRecord], unit: WeightUnit) -> SetTotals {
  var totals = SetTotals()
  for exercise in exercises {
    for set in exercise.sets {
      totals.add(set, in: unit)
    }
  }
  return totals
}

private func statsLine(duration: String, totals: SetTotals, unit: WeightUnit) -> String {
  var parts: [String] = []
  if !duration.isEmpty {
    parts.append(duration)
  }
  parts.append(HistoryListCopy.count(totals.sets, one: "set", many: "sets"))
  // A run or plank has no reps or lifted volume, and "0 kg" reads as an error.
  if totals.reps > 0 {
    parts.append(HistoryListCopy.count(totals.reps, one: "rep", many: "reps"))
  }
  let quantities = statTiles(duration: "", totals: totals, unit: unit).dropFirst()
  parts.append(contentsOf: quantities.map(\.value))
  return parts.joined(separator: " · ")
}

private func statTiles(
  duration: String, totals: SetTotals, unit: WeightUnit
) -> [SummaryStats.Tile] {
  var tiles: [SummaryStats.Tile] = []
  if !duration.isEmpty {
    tiles.append(SummaryStats.Tile(label: String(localized: "Duration"), value: duration))
  }
  tiles.append(SummaryStats.Tile(label: String(localized: "Sets"), value: "\(totals.sets)"))
  let volume = formatQuantity(totals.volume)
  if volume != "0" {
    tiles.append(
      SummaryStats.Tile(label: String(localized: "Volume"), value: "\(volume) \(unit.rawValue)"))
  }
  let distance = formatQuantity(totals.distance)
  if distance != "0" {
    tiles.append(SummaryStats.Tile(label: String(localized: "Distance"), value: "\(distance) km"))
  }
  return tiles
}

private func exerciseLine(_ exercise: ExerciseRecord) -> SummaryStats.ExerciseLine {
  SummaryStats.ExerciseLine(
    index: exercise.index, name: exercise.name, sets: groupedSets(exercise.sets))
}

private struct SetRun {
  var count: Int
  var label: String
}

private func groupedSets(_ sets: [SetRecord]) -> String {
  var runs: [SetRun] = []
  for set in sets {
    let label = (set.warmup ? String(localized: "Warm-up") + " · " : "") + setLabel(set)
    if let index = runs.indices.last, runs[index].label == label {
      runs[index].count += 1
    } else {
      runs.append(SetRun(count: 1, label: label))
    }
  }
  return runs.map { run in
    run.count == 1 ? run.label : "\(run.count) sets · \(run.label)"
  }.joined(separator: "\n")
}

private func setLabel(_ set: SetRecord) -> String {
  switch set.body {
  case .load(let weight, let unit, _, let reps):
    return loadLabel(weight: weight, unit: unit, reps: reps)
  case .timed(let duration):
    return duration
  case .distance(let distance):
    return distance
  case .cardio(let distance, let duration, _):
    return "\(distance) × \(duration)"
  case .labeled(let label, let value):
    return "\(named(label)) \(value)"
  }
}

private func loadLabel(weight: Double?, unit: SetUnitView, reps: UInt32) -> String {
  switch unit {
  case .bodyweight:
    return "BW × \(reps)"
  case .kg:
    return "\(formatQuantity(weight ?? 0)) kg × \(reps)"
  case .lbs:
    return "\(formatQuantity(weight ?? 0)) lb × \(reps)"
  }
}

private func named(_ label: SetLabelView) -> String {
  switch label {
  case .distance: String(localized: "Distance")
  case .pace: String(localized: "Pace")
  case .target: String(localized: "Target")
  case .time: String(localized: "Time")
  case .duration: String(localized: "Duration")
  }
}

// The finish line is a fixed English sentence, so the separator stays a comma
// even when the phone groups digits another way.
private func formatQuantity(_ value: Double) -> String {
  WeightText.format(value, grouped: true)
}
