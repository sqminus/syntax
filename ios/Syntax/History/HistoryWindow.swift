import Foundation

enum HistoryWindow {
  static func includes(day: String?, today: Date, calendar: Calendar) -> Bool {
    guard let day,
      let date = MuscleRecency.date(fromHeading: String(day.prefix(10)), calendar: calendar)
    else { return true }
    let start = calendar.startOfDay(for: date)
    let end = calendar.startOfDay(for: today)
    return (calendar.dateComponents([.day], from: start, to: end).day ?? 0) <= 90
  }
}
