struct WorkoutSetSummary: Equatable, Sendable {
  let count: Int
  let bestSet: String?

  var countLabel: String {
    HistoryListCopy.count(count, one: "set", many: "sets")
  }

  init(_ sets: [SetRecord]) {
    count = sets.count
    var best: (set: SetRecord, kilograms: Double, reps: UInt32)?
    for set in sets where !set.warmup {
      guard case .load(let weight, let unit, _, let reps) = set.body else { continue }
      let kilograms =
        unit == .bodyweight ? 0 : WorkoutWorkingLoad.kilograms(weight ?? 0, unit: unit)
      guard kilograms.isFinite else { continue }
      if let current = best,
        !WorkoutWorkingLoad.beats(
          weight: kilograms, reps: reps, priorWeight: current.kilograms, priorReps: current.reps)
      {
        continue
      }
      best = (set, kilograms, reps)
    }
    bestSet = best.map { LibrarySessionHistory.setText($0.set) }
  }
}
