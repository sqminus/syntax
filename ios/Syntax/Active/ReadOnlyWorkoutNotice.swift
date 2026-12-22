import SwiftUI

extension ActiveWorkoutModel {
  /// Nil when the file is editable. The SDK lists why a file is read-only as diagnostics.
  var readOnlyReasons: [String]? {
    guard let document, document.editability == .readOnly else { return nil }
    var seen = Set<String>()
    return document.diagnostics
      .map { HistoryNoticeWording.wording(construct: $0.construct) }
      .filter { seen.insert($0).inserted }
  }
}

struct ReadOnlyWorkoutNotice: View {
  let reasons: [String]

  @PaletteScheme private var colorScheme

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      Text(ActiveCopy.readOnly)
        .font(DesignTokens.font(.body))
        .foregroundStyle(DesignTokens.color(.ink1, scheme: colorScheme))
      ForEach(reasons, id: \.self) { reason in
        Text(reason)
          .font(DesignTokens.font(.label))
          .foregroundStyle(DesignTokens.color(.ink2, scheme: colorScheme))
      }
    }
    .fixedSize(horizontal: false, vertical: true)
    .accessibilityElement(children: .combine)
    .accessibilityIdentifier("active-read-only")
  }
}
