import Foundation

/// The one display form for a logged weight or other set quantity.
enum WeightText {
  private static let maxFractionDigits = 2

  // Fixed POSIX digits so a set reads the same in Summary, History and PREVIOUS
  // regardless of the phone's locale; grouping is a plain comma.
  static func format(_ value: Double, grouped: Bool = false) -> String {
    guard value.isFinite else { return "0" }
    var text = String(
      format: "%.\(maxFractionDigits)f", locale: Locale(identifier: "en_US_POSIX"), abs(value))
    while text.hasSuffix("0") { text.removeLast() }
    if text.hasSuffix(".") { text.removeLast() }
    if grouped { text = groupingThousands(text) }
    let isZero = text.allSatisfy { $0 == "0" || $0 == "." }
    return value < 0 && !isZero ? "-\(text)" : text
  }

  private static func groupingThousands(_ text: String) -> String {
    let parts = text.split(separator: ".", maxSplits: 1)
    let digits = String(parts[0])
    var groups: [String] = []
    var end = digits.endIndex
    while end != digits.startIndex {
      let start = digits.index(end, offsetBy: -3, limitedBy: digits.startIndex) ?? digits.startIndex
      groups.append(String(digits[start..<end]))
      end = start
    }
    let whole = groups.reversed().joined(separator: ",")
    return parts.count == 2 ? "\(whole).\(parts[1])" : whole
  }
}
