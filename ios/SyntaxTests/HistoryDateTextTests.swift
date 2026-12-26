import XCTest

@testable import Syntax

final class HistoryDateTextTests: XCTestCase {
  func testHistoryDurationUsesCompactUnits() {
    XCTAssertEqual(HistoryDurationText.display("1s"), "1s")
    XCTAssertEqual(HistoryDurationText.display("59s"), "59s")
    XCTAssertEqual(HistoryDurationText.display("60s"), "1m")
    XCTAssertEqual(HistoryDurationText.display("45m"), "45m")
    XCTAssertEqual(HistoryDurationText.display("1h 5m"), "1h 5m")
  }

  func testNewYearUsesLocalizedLabelsAndSameVaultDay() {
    let english = HistoryDateText.placement("2026-01-01", locale: Locale(identifier: "en_US"))
    let chinese = HistoryDateText.placement("2026-01-01", locale: Locale(identifier: "zh_Hans_CN"))
    XCTAssertEqual(english.monthKey, "2026-01")
    XCTAssertEqual(chinese.monthKey, english.monthKey)
    XCTAssertEqual(english.dayNumber, "1")
    XCTAssertEqual(chinese.dayNumber, english.dayNumber)
    XCTAssertEqual(english.monthTitle, "January 2026")
    XCTAssertEqual(chinese.monthTitle, "2026年1月")
    XCTAssertEqual(english.weekday, "THU")
    XCTAssertEqual(chinese.weekday, "周四")
    XCTAssertTrue(english.label.contains("Jan 1"))
    XCTAssertTrue(chinese.label.contains("1月1日"))
  }

  func testEnglishTitleAndISOHeadingKeepTheirStorageFormat() {
    let date = HistoryDateText.resolve(
      heading: nil, metadata: nil, title: "February 29, 2024 Legs", fileName: "legs.md")
    XCTAssertEqual(date, "2024-02-29")
    XCTAssertEqual(HistoryDateText.validISO(date), date)
    XCTAssertNil(HistoryDateText.validISO("2026-02-29"))
    let day = HistoryDateText.placement(date, locale: Locale(identifier: "zh_Hans_CN"))
    XCTAssertEqual(day.monthKey, "2024-02")
    XCTAssertEqual(day.dayNumber, "29")
    XCTAssertEqual(HistoryDateText.placement(nil).monthKey, HistoryDateText.undatedKey)
  }
}
