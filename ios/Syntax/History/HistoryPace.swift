import Foundation

/// Pace from the SDK's canonical distance and duration strings, such as `1km` and `4:35`.
///
/// `SetBodyView.cardio` exposes `distance` and `duration` as strings. The value
/// API has no numeric distance or time on a set. Kilometers and meters are
/// reported per kilometer. Miles are reported per mile. The clock is rounded
/// to the nearest second.
enum HistoryPace {
  static func pace(distance: String, duration: String) -> String? {
    guard let length = length(from: distance), length.amount > 0,
      let seconds = seconds(from: duration), seconds > 0
    else {
      return nil
    }

    let perUnit: Decimal
    let suffix: String
    switch length.unit {
    case "mi":
      perUnit = seconds / length.amount
      suffix = "/mi"
    default:
      let meters = length.unit == "km" ? length.amount * 1000 : length.amount
      guard meters > 0 else { return nil }
      perUnit = seconds * 1000 / meters
      suffix = "/km"
    }
    guard let rounded = roundToInt(perUnit), rounded >= 0 else { return nil }
    return formatClock(seconds: rounded) + suffix
  }

  static func kilometers(from distance: String) -> Double? {
    meters(from: distance).map { $0 / 1_000 }
  }

  static func meters(from distance: String) -> Double? {
    guard let length = length(from: distance) else { return nil }
    let amount = NSDecimalNumber(decimal: length.amount).doubleValue
    switch length.unit {
    case "km": return amount * 1_000
    case "mi": return amount * 1_609.344
    default: return amount
    }
  }

  static func durationSeconds(from token: String) -> Double? {
    guard let parsed = seconds(from: token) else { return nil }
    let amount = NSDecimalNumber(decimal: parsed).doubleValue
    return amount.isFinite && amount > 0 ? amount : nil
  }

  private static let posix = Locale(identifier: "en_US_POSIX")

  private struct Length {
    var amount: Decimal
    var unit: String
  }

  private static func length(from canonical: String) -> Length? {
    let units = ["km", "mi", "m"]
    for unit in units where canonical.hasSuffix(unit) {
      let digits = String(canonical.dropLast(unit.count))
      guard !digits.isEmpty,
        let amount = Decimal(string: digits, locale: posix),
        amount >= 0
      else {
        return nil
      }
      return Length(amount: amount, unit: unit)
    }
    return nil
  }

  private static func seconds(from token: String) -> Decimal? {
    let parts = token.split(separator: ":", omittingEmptySubsequences: false).map(String.init)
    switch parts.count {
    case 1:
      return singleDuration(parts[0])
    case 2:
      guard let minutes = Decimal(string: parts[0], locale: posix),
        let secs = clock(parts[1])
      else {
        return nil
      }
      return minutes * 60 + secs
    case 3:
      guard let hours = Decimal(string: parts[0], locale: posix),
        let minutes = clock(parts[1]),
        let secs = clock(parts[2])
      else {
        return nil
      }
      return hours * 3600 + minutes * 60 + secs
    default:
      return nil
    }
  }

  private static func singleDuration(_ token: String) -> Decimal? {
    if token.hasSuffix("s"), token.count > 1 {
      return Decimal(string: String(token.dropLast()), locale: posix)
    }
    if token.hasSuffix("m"), token.count > 1 {
      guard let minutes = Decimal(string: String(token.dropLast()), locale: posix) else {
        return nil
      }
      return minutes * 60
    }
    return Decimal(string: token, locale: posix)
  }

  private static func clock(_ token: String) -> Decimal? {
    var text = token
    if let last = text.last, last == "s" || last == "m" {
      text.removeLast()
    }
    guard text.count == 2, text.allSatisfy(\.isNumber) else { return nil }
    return Decimal(string: text, locale: posix)
  }

  private static func roundToInt(_ value: Decimal) -> Int? {
    var number = value
    var rounded = Decimal()
    NSDecimalRound(&rounded, &number, 0, .plain)
    let asNumber = NSDecimalNumber(decimal: rounded)
    if asNumber == .notANumber { return nil }
    return asNumber.intValue
  }

  private static func formatClock(seconds: Int) -> String {
    let hours = seconds / 3600
    let minutes = (seconds % 3600) / 60
    let secs = seconds % 60
    if hours > 0 {
      return "\(hours):\(two(minutes)):\(two(secs))"
    }
    return "\(minutes):\(two(secs))"
  }

  private static func two(_ value: Int) -> String {
    value < 10 ? "0\(value)" : "\(value)"
  }
}
