import Foundation

enum HistoryRecordUnit: Equatable, Hashable, Sendable {
  case kg
  case lbs

  init?(_ unit: SetUnitView) {
    switch unit {
    case .kg:
      self = .kg
    case .lbs:
      self = .lbs
    case .bodyweight:
      return nil
    }
  }

  var label: String {
    switch self {
    case .kg:
      "kg"
    case .lbs:
      "lbs"
    }
  }
}

struct HistoryRecordMark: Equatable, Sendable {
  var weight: Double
  var reps: UInt32
  var unit: HistoryRecordUnit
  var date: String?
  var estimatedOneRepMax: Double
  var fileName: String?

  var kilograms: Double { WorkoutWorkingLoad.kilograms(weight, unit: unit == .lbs ? .lbs : .kg) }
  var estimatedKilograms: Double {
    WorkoutWorkingLoad.kilograms(estimatedOneRepMax, unit: unit == .lbs ? .lbs : .kg)
  }
}

struct HistoryUnitRecord: Equatable, Identifiable, Sendable {
  var bestSet: HistoryRecordMark
  var bestEstimate: HistoryRecordMark

  var id: String { bestSet.unit.label }
}

struct HistoryPerformanceMark: Equatable, Identifiable, Sendable {
  let performance: SetPerformance
  let date: String?
  let fileName: String?

  var id: SetPerformance.Kind { performance.kind }
}

struct HistoryRecordRow: Equatable, Identifiable, Sendable {
  var name: String
  var units: [HistoryUnitRecord]
  var performances: [HistoryPerformanceMark] = []

  var id: String { historyRecordKey(name) }
}

enum HistoryRecordText {
  static func setLine(_ mark: HistoryRecordMark) -> String {
    let amount = WeightText.format(mark.weight)
    return "\(amount)\(mark.unit.label) × \(mark.reps)"
  }

  static func estimateLine(_ mark: HistoryRecordMark) -> String {
    let amount = WeightText.format(mark.estimatedOneRepMax)
    return "\(amount)\(mark.unit.label)"
  }

  static func date(_ mark: HistoryRecordMark) -> String {
    mark.date ?? HistoryCopy.noDate
  }
}

enum HistoryPersonalRecords {
  private static let epleyDivisor = 30.0
  private static let halfStep = 0.5

  static func estimatedOneRepMax(weight: Double, reps: UInt32) -> Double {
    roundedToHalf(unrounded(weight: weight, reps: reps))
  }

  static func rows(in sessions: [ExerciseHistoryLookup.IndexedSession]) -> [HistoryRecordRow] {
    rows(inNewestFirst: newestFirst(sessions))
  }

  static func rows(inNewestFirst sessions: [ExerciseHistoryLookup.IndexedSession])
    -> [HistoryRecordRow]
  {
    var board = RecordBoard()
    for session in sessions {
      board.add(session)
    }
    return board.rows
  }

  static func matching(
    _ rows: [HistoryRecordRow], query: String, includeLocalizedNames: Bool = false
  ) -> [HistoryRecordRow] {
    let needle = historyRecordKey(query)
    guard !needle.isEmpty else { return rows }
    return rows.filter { row in
      let candidates =
        includeLocalizedNames
        ? ExerciseCatalog.historySearchNames(for: row.name) : [row.name]
      return candidates.contains { historyRecordKey($0).contains(needle) }
    }
  }

  // A one-rep set is already a max, so the rep term starts at two reps.
  private static func unrounded(weight: Double, reps: UInt32) -> Double {
    guard reps > 1 else { return weight }
    return weight * (Double(reps) + epleyDivisor) / epleyDivisor
  }

  private static func roundedToHalf(_ value: Double) -> Double {
    (value / halfStep).rounded() * halfStep
  }

  // A missing date sorts after every dated day. Equal days keep incoming order.
  private static func newestFirst(
    _ sessions: [ExerciseHistoryLookup.IndexedSession]
  ) -> [ExerciseHistoryLookup.IndexedSession] {
    sessions.sorted { isNewer($0.headingDay, than: $1.headingDay) }
  }

  private static func isNewer(_ lhs: String?, than rhs: String?) -> Bool {
    guard let left = lhs else { return false }
    guard let right = rhs else { return true }
    return left > right
  }
}

private func historyRecordKey(_ text: String) -> String {
  text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
}

private struct RecordBoard {
  private var titles: [String: String] = [:]
  private var slots: [String: HistoryUnitRecord] = [:]
  private var performances: [String: [SetPerformance.Kind: HistoryPerformanceMark]] = [:]

  var rows: [HistoryRecordRow] {
    titles.map { key, name in
      let marks = SetPerformance.Kind.allCases.compactMap { performances[key]?[$0] }
      return HistoryRecordRow(name: name, units: slots[key].map { [$0] } ?? [], performances: marks)
    }
    .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
  }

  mutating func add(_ session: ExerciseHistoryLookup.IndexedSession) {
    for exercise in session.exercises {
      let name = exercise.name.trimmingCharacters(in: .whitespacesAndNewlines)
      let key = historyRecordKey(name)
      guard !key.isEmpty else { continue }
      for set in exercise.sets {
        guard let performance = SetPerformance(set) else { continue }
        if titles[key] == nil { titles[key] = name }
        store(performance, key: key, session: session)
      }
    }
  }

  private mutating func store(
    _ performance: SetPerformance, key: String, session: ExerciseHistoryLookup.IndexedSession
  ) {
    if case .strength(let set) = performance {
      storeStrength(
        HistoryRecordMark(
          weight: set.weight, reps: set.reps, unit: set.unit, date: session.headingDay,
          estimatedOneRepMax: set.estimatedOneRepMax, fileName: session.fileName),
        key: key)
    } else if performances[key]?[performance.kind].map({
      performance.beats($0.performance)
    }) ?? true {
      performances[key, default: [:]][performance.kind] = HistoryPerformanceMark(
        performance: performance, date: session.headingDay, fileName: session.fileName)
    }
  }

  private mutating func storeStrength(_ mark: HistoryRecordMark, key: String) {
    if var slot = slots[key] {
      if WorkoutWorkingLoad.beats(
        weight: mark.kilograms, reps: mark.reps,
        priorWeight: slot.bestSet.kilograms, priorReps: slot.bestSet.reps)
      {
        slot.bestSet = mark
      }
      if mark.estimatedKilograms > slot.bestEstimate.estimatedKilograms {
        slot.bestEstimate = mark
      }
      slots[key] = slot
    } else {
      slots[key] = HistoryUnitRecord(bestSet: mark, bestEstimate: mark)
    }
  }

}
