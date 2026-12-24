import XCTest

@testable import Syntax

final class ParityVectorTests: XCTestCase {
  private typealias Row = [String: Any]

  private static let kinds: Set<String> = [
    "plates", "plate_presets", "plate_parse", "warmup_numbers", "planning",
  ]

  private func fixture() throws -> Row {
    let url = URL(fileURLWithPath: #filePath)
      .deletingLastPathComponent()
      .deletingLastPathComponent()
      .deletingLastPathComponent()
      .appendingPathComponent("fixtures/parity/vectors.json")
    let object = try JSONSerialization.jsonObject(with: Data(contentsOf: url))
    return try XCTUnwrap(object as? Row)
  }

  private func rows(_ name: String) throws -> [Row] {
    let rows = try XCTUnwrap(fixture()[name] as? [Row], name)
    XCTAssertFalse(rows.isEmpty, name)
    return rows
  }

  private func unit(_ name: String) throws -> WeightUnit {
    try XCTUnwrap(WeightUnit(rawValue: name), name)
  }

  func testFixtureHasOnlyKnownKinds() throws {
    XCTAssertEqual(Set(try fixture().keys), Self.kinds)
  }

  func testPlateVectors() throws {
    for row in try rows("plates") {
      let id = try XCTUnwrap(row["id"] as? String)
      let result = PlateCalculator.solve(
        target: try XCTUnwrap(row["target"] as? Double, id),
        bar: try XCTUnwrap(row["bar"] as? Double, id),
        unit: try unit(XCTUnwrap(row["unit"] as? String, id)),
        plates: row["available"] as? [Double])
      XCTAssertEqual(result.perSide, try XCTUnwrap(row["per_side"] as? [Double], id), id)
      XCTAssertEqual(result.loaded, try XCTUnwrap(row["loaded"] as? Double, id), accuracy: 1e-9, id)
      XCTAssertEqual(PlateCalculator.note(for: result), row["note"] as? String, id)
      let expected: PlateBreakdown.Fit
      switch row["fit"] as? String {
      case "exact": expected = .exact
      case "bar_only": expected = .barOnly
      case "remainder": expected = .remainder(try XCTUnwrap(row["short"] as? Double, id))
      default: return XCTFail("\(id) fit")
      }
      XCTAssertEqual(result.fit, expected, id)
    }
  }

  func testPlatePresets() throws {
    let presets = try XCTUnwrap(fixture()["plate_presets"] as? [String: Row])
    XCTAssertEqual(Set(presets.keys), Set(WeightUnit.allCases.map(\.rawValue)))
    for unit in WeightUnit.allCases {
      let preset = try XCTUnwrap(presets[unit.rawValue], unit.rawValue)
      XCTAssertEqual(PlateCalculator.bars(for: unit), preset["bars"] as? [Double], unit.rawValue)
      XCTAssertEqual(
        PlateCalculator.plates(for: unit), preset["plates"] as? [Double], unit.rawValue)
    }
  }

  func testPlateParse() throws {
    for row in try rows("plate_parse") {
      let text = try XCTUnwrap(row["text"] as? String)
      let parsed = PlateCalculator.parse(text)
      if row["value"] is NSNull {
        XCTAssertNil(parsed, text)
      } else {
        let value = try XCTUnwrap(row["value"] as? Double, text)
        XCTAssertEqual(try XCTUnwrap(parsed, text), value, accuracy: 1e-9, text)
      }
    }
  }

  func testWarmupNumbers() throws {
    for row in try rows("warmup_numbers") {
      let id = try XCTUnwrap(row["id"] as? String)
      let logged = try XCTUnwrap(row["logged"] as? [Bool], id)
      let draft = try XCTUnwrap(row["draft"] as? [Bool], id)
      let sets = logged.enumerated().map { index, warmup in
        SetRecord(
          index: UInt32(index), raw: "", warmup: warmup, note: nil, rpe: nil,
          body: .load(weight: 40, unit: .kg, unitExplicit: true, reps: 8))
      }
      let exercise = ExerciseRecord(
        index: 0, level: 2, rawHeading: "Bench Press", name: "Bench Press", sets: sets)
      let numbers = (0..<(logged.count + draft.count)).map { index in
        ExerciseHistoryLookup.workingSetNumber(at: index, in: exercise) {
          draft.indices.contains($0 - logged.count) ? draft[$0 - logged.count] : false
        }
      }
      XCTAssertEqual(numbers, try XCTUnwrap(row["numbers"] as? [Int], id), id)
    }
  }

  func testPlanningVectors() throws {
    for row in try rows("planning") {
      let id = try XCTUnwrap(row["id"] as? String)
      let planning = VaultPlanning(
        scheduleMarkdown: try XCTUnwrap(row["schedule"] as? String, id),
        goalsMarkdown: try XCTUnwrap(row["goals"] as? String, id))
      let days = planning.days
      let planned = try XCTUnwrap(row["planned"] as? [String: [String]], id)
      for (day, titles) in planned {
        XCTAssertEqual(days[day]?.planned.map(\.title) ?? [], titles, "\(id) \(day)")
      }
      let goals = try XCTUnwrap(row["goals_due"] as? [String: [String]], id)
      for (day, titles) in goals {
        XCTAssertEqual(days[day]?.goals.map(\.title) ?? [], titles, "\(id) \(day)")
      }
      for day in try XCTUnwrap(row["absent"] as? [String], id) {
        XCTAssertTrue(days[day]?.planned.isEmpty ?? true, "\(id) \(day)")
        XCTAssertTrue(days[day]?.goals.isEmpty ?? true, "\(id) \(day)")
      }
    }
  }
}
