import Foundation

/// Colon-free time entry (`230` -> `2:30`, `45` -> `0:45`) and ±15s stepping.
enum GymTimeFormatter {
  private static let maxDigits = 6

  static func formatDigits(_ raw: String) -> String {
    let digits = significantDigits(raw)
    guard !digits.isEmpty else { return "" }
    let capped = String(digits.prefix(maxDigits))
    switch capped.count {
    case 1:
      return "0:0\(capped)"
    case 2:
      return "0:\(capped)"
    case 3, 4:
      let seconds = capped.suffix(2)
      let minutes = capped.dropLast(2)
      return "\(minutes):\(seconds)"
    default:
      let seconds = capped.suffix(2)
      let minutes = capped.dropLast(2).suffix(2)
      let hours = capped.dropLast(4)
      return "\(hours):\(minutes):\(seconds)"
    }
  }

  static func appending(_ digit: Character, to current: String) -> String {
    guard digit.isASCII, digit.isNumber else { return current }
    let digits = significantDigits(current)
    guard digits.count < maxDigits else { return current }
    let next = digits == "0" ? String(digit) : digits + String(digit)
    return formatDigits(next)
  }

  static func backspacing(from current: String) -> String {
    let digits = significantDigits(current)
    guard !digits.isEmpty else { return "" }
    let remaining = String(digits.dropLast())
    return formatDigits(remaining)
  }

  static func stepping(_ current: String, bySeconds delta: Int) -> String {
    let base = totalSeconds(from: current) ?? 0
    let (seconds, overflow) = base.addingReportingOverflow(delta)
    return formatSeconds(overflow ? base : seconds)
  }

  static func totalSeconds(from text: String) -> Int? {
    var value = SetEntryDraft.normalizeDuration(text)
    guard FocusLoggedLine.isDuration(value) else { return nil }
    let multiplier = value.hasSuffix("m") && !value.contains(":") ? 60 : 1
    if value.hasSuffix("s") || value.hasSuffix("m") { value.removeLast() }
    var seconds = 0
    for part in value.split(separator: ":") {
      guard let component = Int(part) else { return nil }
      let (scaled, overflow) = seconds.multipliedReportingOverflow(by: 60)
      let (sum, sumOverflow) = scaled.addingReportingOverflow(component)
      guard !overflow, !sumOverflow else { return nil }
      seconds = sum
    }
    let (total, overflow) = seconds.multipliedReportingOverflow(by: multiplier)
    return overflow ? nil : total
  }

  static func formatSeconds(_ total: Int) -> String {
    let clamped = max(0, total)
    let hours = clamped / 3600
    let minutes = (clamped % 3600) / 60
    let seconds = clamped % 60
    if hours > 0 {
      return "\(hours):" + String(format: "%02d:%02d", minutes, seconds)
    }
    return String(format: "%d:%02d", minutes, seconds)
  }

  private static func significantDigits(_ text: String) -> String {
    let onlyDigits = text.filter { $0.isASCII && $0.isNumber }
    let stripped = onlyDigits.drop(while: { $0 == "0" })
    if stripped.isEmpty {
      return onlyDigits.isEmpty ? "" : "0"
    }
    return String(stripped)
  }
}
