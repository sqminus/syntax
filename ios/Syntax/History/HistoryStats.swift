import Foundation

enum HistoryStatsDates {
  static let daysPerWeek = 7

  /// Vault dates are ISO `YYYY-MM-DD` whatever calendar the device uses.
  static var calendar: Calendar { gregorian(matching: .current) }

  static func gregorian(matching system: Calendar) -> Calendar {
    var result = Calendar(identifier: .gregorian)
    result.locale = system.locale
    result.timeZone = system.timeZone
    result.firstWeekday = system.firstWeekday
    return result
  }

  static func weekStart(_ day: Date, calendar: Calendar) -> Date? {
    let start = calendar.startOfDay(for: day)
    let weekday = calendar.component(.weekday, from: start)
    let back = (weekday - calendar.firstWeekday + Self.daysPerWeek) % Self.daysPerWeek
    return addingDays(-back, to: start, calendar: calendar)
  }

  static func addingDays(_ days: Int, to date: Date, calendar: Calendar) -> Date? {
    calendar.date(byAdding: .day, value: days, to: date).map { calendar.startOfDay(for: $0) }
  }

  static func dayID(_ date: Date, calendar: Calendar) -> String {
    VaultDayKey.format(date, calendar: calendar)
  }

  static func monthStart(_ day: Date, calendar: Calendar) -> Date? {
    let parts = calendar.dateComponents([.year, .month], from: day)
    return calendar.date(from: DateComponents(year: parts.year, month: parts.month, day: 1))
  }
}
