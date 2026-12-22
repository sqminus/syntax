import XCTest

@testable import Syntax

final class HistoryWindowTests: XCTestCase {
  func testCalendarDayCutoff() throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "America/Los_Angeles"))
    let today = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 4, day: 1)))
    XCTAssertTrue(HistoryWindow.includes(day: "2026-01-01", today: today, calendar: calendar))
    XCTAssertFalse(HistoryWindow.includes(day: "2025-12-31", today: today, calendar: calendar))
    XCTAssertTrue(HistoryWindow.includes(day: nil, today: today, calendar: calendar))
  }
}
