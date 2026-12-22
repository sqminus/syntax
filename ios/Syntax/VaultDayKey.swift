import Foundation

/// `YYYY-MM-DD` for vault headings, workout file names, and schedule or goal days.
enum VaultDayKey {
  static func format(
    _ date: Date,
    calendar: Calendar,
    missingYear: Int = 0,
    missingMonth: Int = 0,
    missingDay: Int = 0
  ) -> String {
    let parts = calendar.dateComponents([.year, .month, .day], from: date)
    return String(
      format: "%04d-%02d-%02d",
      parts.year ?? missingYear,
      parts.month ?? missingMonth,
      parts.day ?? missingDay
    )
  }

  /// `strict` keeps impossible days nil.
  /// A lenient calendar otherwise rolls `2026-02-31` into March.
  static func parse(_ text: String, calendar: Calendar, strict: Bool) -> Date? {
    let parts = text.split(separator: "-")
    guard parts.count == 3,
      let year = Int(parts[0]),
      let month = Int(parts[1]),
      let day = Int(parts[2]),
      let date = calendar.date(from: DateComponents(year: year, month: month, day: day))
    else { return nil }
    guard !strict || roundTrips(year: year, month: month, day: day, date: date, calendar: calendar)
    else { return nil }
    return date
  }

  private static func roundTrips(
    year: Int, month: Int, day: Int, date: Date, calendar: Calendar
  ) -> Bool {
    let back = calendar.dateComponents([.year, .month, .day], from: date)
    return back.year == year && back.month == month && back.day == day
  }
}
