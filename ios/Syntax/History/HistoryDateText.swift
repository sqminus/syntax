import Foundation

enum HistoryDateText {
  static let undatedKey = "undated"

  struct Placement: Equatable {
    var label: String
    var dayNumber: String = ""
    var weekday: String = ""
    var monthKey: String
    var monthTitle: String
  }

  static func resolve(
    heading: String?, metadata: String?, title: String?, fileName: String
  ) -> String? {
    validISO(heading) ?? validISO(metadata) ?? proseDay(title)
      ?? validISO(String(fileName.prefix(10)))
  }

  static func validISO(_ text: String?) -> String? {
    guard let text, text.wholeMatch(of: #/[0-9]{4}-[0-9]{2}-[0-9]{2}/#) != nil,
      day(text) != nil
    else { return nil }
    return text
  }

  private static func proseDay(_ title: String?) -> String? {
    guard let title,
      let prefix = title.prefixMatch(
        of: #/(?:[0-9]{1,2} [A-Za-z]+ [0-9]{4}|[A-Za-z]+ [0-9]{1,2}, [0-9]{4})(?= |$)/#)
    else { return nil }
    for formatter in proseFormatters {
      if let date = formatter.date(from: String(prefix.output)) {
        return VaultDayKey.format(date, calendar: calendar)
      }
    }
    return nil
  }

  private static let proseFormatters = ["d MMM yyyy", "d MMMM yyyy", "MMM d, yyyy", "MMMM d, yyyy"]
    .map { pattern in
      let formatter = DateFormatter()
      formatter.locale = Locale(identifier: "en_US_POSIX")
      formatter.calendar = calendar
      formatter.timeZone = calendar.timeZone
      formatter.dateFormat = pattern
      formatter.isLenient = false
      return formatter
    }

  static func placement(_ heading: String?) -> Placement {
    guard let day = Self.day(heading),
      case let parts = Self.calendar.dateComponents([.year, .month], from: day),
      let year = parts.year, let month = parts.month,
      Self.months.indices.contains(month - 1)
    else {
      return Placement(
        label: HistoryCopy.noDate, monthKey: Self.undatedKey, monthTitle: HistoryCopy.noDate)
    }
    let key = String(format: "%04d-%02d", year, month)
    return Placement(
      label: day.formatted(Self.cardStyle),
      dayNumber: day.formatted(Self.baseStyle.day()),
      weekday: day.formatted(Self.baseStyle.weekday(.abbreviated)).uppercased(),
      monthKey: key, monthTitle: "\(Self.months[month - 1]) \(year)")
  }

  /// "Sun, Jun 7": the month heading above already carries the year.
  private static let cardStyle = baseStyle.weekday(.abbreviated).month(.abbreviated).day()

  private static let baseStyle = Date.FormatStyle(
    date: .omitted, time: .omitted, locale: Locale(identifier: "en_US_POSIX"),
    calendar: calendar, timeZone: calendar.timeZone)

  private static let months = [
    "January", "February", "March", "April", "May", "June",
    "July", "August", "September", "October", "November", "December",
  ]

  private static let calendar: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? calendar.timeZone
    return calendar
  }()

  private static func day(_ heading: String?) -> Date? {
    guard let heading else { return nil }
    return MuscleRecency.date(fromHeading: heading, calendar: Self.calendar)
  }
}
