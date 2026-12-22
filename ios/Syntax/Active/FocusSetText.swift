import Foundation

enum FocusSetText {
  static func line(for set: SetRecord) -> String {
    switch set.body {
    case .load(let weight, let unit, _, let reps):
      loadLine(weight: weight, unit: unit, reps: reps)
    case .timed(let duration):
      duration
    case .distance(let distance):
      distance
    case .cardio(let distance, let duration, let load):
      cardioLine(distance: distance, duration: duration, load: load)
    case .labeled(_, let value):
      value
    }
  }

  static let noPace = "—"

  static func pace(distance: String, duration: String) -> String {
    let compact = distance.filter { !$0.isWhitespace }.lowercased()
    guard let pace = HistoryPace.pace(distance: compact, duration: duration),
      !pace.hasPrefix("0:00/")
    else { return noPace }
    return pace
  }

  static func pace(for set: SetRecord) -> String? {
    guard case .cardio(let distance, let duration, _) = set.body else { return nil }
    let computed = pace(distance: distance, duration: duration)
    return computed == noPace ? nil : computed
  }

  static func line(for draft: SetEntryDraft) -> String {
    if draft.bodyweight { return "BW × \(draft.reps)" }
    return "\(draft.weight) × \(draft.reps)"
  }

  /// The text for each value column of a read-only row, in header order.
  static func cells(for draft: SetEntryDraft, kind: SetTableKind) -> [String] {
    switch kind {
    case .load(let unit): [displayWeight(for: draft, headerUnit: unit), draft.reps]
    case .bodyweight: [draft.reps]
    case .timed: [draft.duration]
    case .cardio: [draft.distance, draft.duration]
    case .loadedDistance(let mass, _):
      [displayLoad(for: draft, headerUnit: mass), draft.distance, draft.duration]
    }
  }

  private static func cardioLine(
    distance: String, duration: String, load: CardioLoadView?
  ) -> String {
    if let load {
      let unit = load.unit == .lbs ? "lb" : "kg"
      let prefix = "\(WeightText.format(load.weight))\(unit) × \(distance)"
      return duration == "0:00" ? prefix : "\(prefix) · \(duration)"
    }
    return "\(distance) \(duration)"
  }

  private static func displayWeight(for draft: SetEntryDraft, headerUnit: MassUnitSpec) -> String {
    if draft.bodyweight { return "BW" }
    guard !draft.weight.isEmpty, draft.unit != headerUnit else { return draft.weight }
    return "\(draft.weight) \(draft.unit == .lbs ? "lb" : "kg")"
  }

  private static func displayLoad(for draft: SetEntryDraft, headerUnit: MassUnitSpec) -> String {
    guard !draft.load.isEmpty, draft.unit != headerUnit else { return draft.load }
    return "\(draft.load) \(draft.unit == .lbs ? "lb" : "kg")"
  }

  private static func loadLine(weight: Double?, unit: SetUnitView, reps: UInt32) -> String {
    if unit == .bodyweight { return "BW × \(reps)" }
    let amount = weight.map { WeightText.format($0) } ?? ""
    return "\(amount) × \(reps)"
  }
}
