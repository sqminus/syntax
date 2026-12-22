import SwiftUI

enum HistoryDetailHeaderCopy {
  static let duration = "Duration"
  static let sets = "Sets"
  static let volume = "Volume"
}

/// Working-set totals for one saved workout, with volume kept in the unit each set was logged in.
struct HistoryDetailSummary: Equatable {
  var durationMinutes = 0
  var rawDuration = ""
  var setCount = 0
  var kilograms = 0.0
  var pounds = 0.0

  static func make(_ workout: HistoryWorkout) -> HistoryDetailSummary {
    var summary = HistoryDetailSummary()
    let raw = HistoryListGrouping.duration(workout)
    summary.rawDuration = raw?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    summary.durationMinutes = HistoryDurationText.minutes(raw)
    for exercise in workout.parsed?.exercises ?? [] {
      for set in exercise.sets where !set.warmup {
        summary.setCount += 1
        summary.add(set)
      }
    }
    return summary
  }

  private mutating func add(_ set: SetRecord) {
    guard case .load(let weight, let unit, _, let reps) = set.body, let weight, weight.isFinite
    else { return }
    let volume = weight * Double(reps)
    switch unit {
    case .kg: kilograms += volume
    case .lbs: pounds += volume
    case .bodyweight: break
    }
  }

  func volume(in unit: WeightUnit) -> Double {
    WorkoutWorkingLoad.display(
      kilograms + WorkoutWorkingLoad.kilograms(pounds, unit: .lbs), unit: unit)
  }

  var durationText: String {
    guard durationMinutes > 0 else { return rawDuration }
    let hours = durationMinutes / 60
    let minutes = durationMinutes % 60
    if hours == 0 { return "\(minutes) min" }
    return minutes == 0 ? "\(hours)h" : "\(hours)h \(minutes)m"
  }

  /// Duration only when the file records one; volume only when something was lifted.
  func items(unit: WeightUnit) -> [SyntaxStatStrip.Item] {
    var items: [SyntaxStatStrip.Item] = []
    if !durationText.isEmpty {
      items.append(.init(label: HistoryDetailHeaderCopy.duration, value: durationText))
    }
    items.append(.init(label: HistoryDetailHeaderCopy.sets, value: "\(setCount)"))
    let volume = volume(in: unit)
    if volume.rounded() > 0 {
      items.append(
        .init(
          label: HistoryDetailHeaderCopy.volume,
          value: HistoryVolumeText.text(volume, unit: unit)))
    }
    return items
  }
}

/// Duration · Sets · Volume tiles at the top of a saved workout.
struct HistoryDetailHeader: View {
  let summary: HistoryDetailSummary

  @AppStorage(AppSettingsKey.units) private var units = WeightUnit.kilograms

  var body: some View {
    SyntaxStatStrip(summary.items(unit: units), accessibilityIdentifier: "history-detail-stats")
  }
}
