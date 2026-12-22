import Foundation

enum SearchHighlight {
  /// Case-insensitive matches of each query word; one-character words would light up most names.
  static func ranges(in name: String, query: String) -> [Range<String.Index>] {
    let words = query.split(whereSeparator: { !$0.isLetter && !$0.isNumber })
      .map(String.init).filter { $0.count >= 2 }
    var found: [Range<String.Index>] = []
    for word in words {
      var start = name.startIndex
      while let range = name.range(
        of: word, options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
        range: start..<name.endIndex)
      {
        found.append(range)
        start = range.upperBound
      }
    }
    return found.sorted { $0.lowerBound < $1.lowerBound }
  }

  static func text(_ name: String, query: String) -> AttributedString {
    var text = AttributedString(name)
    for range in ranges(in: name, query: query) {
      guard let lower = AttributedString.Index(range.lowerBound, within: text),
        let upper = AttributedString.Index(range.upperBound, within: text)
      else { continue }
      text[lower..<upper].inlinePresentationIntent = .stronglyEmphasized
    }
    return text
  }
}
