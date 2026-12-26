import XCTest

@testable import Syntax

final class WeightTextTests: XCTestCase {
  func testKeepsUpToTwoDecimalsAndTrimsTrailingZeros() {
    XCTAssertEqual(WeightText.format(60), "60")
    XCTAssertEqual(WeightText.format(2.5), "2.5")
    XCTAssertEqual(WeightText.format(18.75), "18.75")
    XCTAssertEqual(WeightText.format(18.70), "18.7")
    XCTAssertEqual(WeightText.format(0), "0")
    XCTAssertEqual(WeightText.format(.nan), "0")
  }

  func testGroupsThousandsOnlyWhenAsked() {
    XCTAssertEqual(WeightText.format(1234.5, grouped: true), "1,234.5")
    XCTAssertEqual(WeightText.format(1234.5), "1234.5")
    XCTAssertEqual(WeightText.format(1_234_567.25, grouped: true), "1,234,567.25")
  }

  func testSummaryKeepsQuarterKilogramPlates() {
    let set = SetRecord(
      index: 0, raw: "18.75kg x 10", warmup: false, note: nil, rpe: nil,
      body: .load(weight: 18.75, unit: .kg, unitExplicit: true, reps: 10))
    let pushdown = ExerciseRecord(
      index: 0, level: 2, rawHeading: "Tricep Pushdown", name: "Tricep Pushdown", sets: [set])
    let stats = SummaryStats.make(exercises: [pushdown], duration: "")
    XCTAssertEqual(stats.exercises.map(\.sets), ["18.75 kg × 10"])
    XCTAssertEqual(stats.line, "1 set · 10 reps · 187.5 kg")
    XCTAssertEqual(FocusSetText.line(for: set), "18.75 × 10")
  }

  func testSummaryGroupsRepeatedSetsAndKeepsUnlabeledCounts() {
    let timed = SetRecord(
      index: 0, raw: "30s", warmup: false, note: nil, rpe: nil, body: .timed(duration: "30s"))
    let empty = SetRecord(
      index: 1, raw: "", warmup: false, note: nil, rpe: nil, body: .timed(duration: ""))
    let plank = ExerciseRecord(
      index: 0, level: 2, rawHeading: "Plank", name: "Plank", sets: [timed, timed, empty, empty])
    let stats = SummaryStats.make(exercises: [plank], duration: "")
    XCTAssertEqual(stats.exercises.map(\.sets), ["2× 30s\n2 sets"])
  }
}
