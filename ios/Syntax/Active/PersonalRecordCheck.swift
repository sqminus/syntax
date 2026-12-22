import Foundation

enum PersonalRecordCheck {
  /// The first working set that beats the history best gets the live badge.
  static func records(in sets: [SetRecord], against bests: ExerciseBests?) -> [Bool] {
    var marked = false
    return sets.map { set in
      guard !marked, let performance = SetPerformance(set),
        bests?.isBeaten(by: performance) == true
      else { return false }
      marked = true
      return true
    }
  }

  static func hasRecord(in sets: [SetRecord], against bests: ExerciseBests?) -> Bool {
    sets.contains { SetPerformance($0).map { bests?.isBeaten(by: $0) == true } ?? false }
  }

  static func bestRecords(in sets: [SetRecord], against bests: ExerciseBests?) -> [SetPerformance] {
    guard let bests else { return [] }
    var found: [SetPerformance.Kind: SetPerformance] = [:]
    for performance in sets.compactMap(SetPerformance.init) where bests.isBeaten(by: performance) {
      if found[performance.kind].map({ performance.beats($0) }) ?? true {
        found[performance.kind] = performance
      }
    }
    return SetPerformance.Kind.allCases.compactMap { found[$0] }
  }

  static func latestIsRecord(in sets: [SetRecord], against bests: ExerciseBests?) -> Bool {
    guard let last = sets.last, let performance = SetPerformance(last) else { return false }
    return bests?.isBeaten(by: performance) == true
  }
}
