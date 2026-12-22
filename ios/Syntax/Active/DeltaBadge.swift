import SwiftUI

struct RecordBadge: View {
  var body: some View {
    BadgeChrome(text: "PR", tone: .green, identifier: "focus-pr", label: "Personal record")
  }
}

struct LiveRecordBadge: View {
  let exercise: ExerciseRecord
  let pulse: Int

  @Environment(ExerciseHistoryIndex.self) private var history
  @State private var showsRecord = false
  @PaletteScheme private var colorScheme

  var body: some View {
    let records = PersonalRecordCheck.bestRecords(
      in: exercise.sets, against: history.bests(for: exercise.name))
    if !records.isEmpty {
      Button {
        showsRecord = true
      } label: {
        RecordBadge()
          .modifier(RecordHighlight(pulse: pulse))
          .frame(minHeight: 44)
          .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityHint("Shows the set that earned this record")
      .popover(isPresented: $showsRecord) {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.sm) {
          Text("New personal record")
            .font(DesignTokens.font(.cardTitle))
          ForEach(records, id: \.kind) { record in
            Text("\(record.recordTitle) · \(record.display())")
              .font(DesignTokens.font(.body))
          }
        }
        .foregroundStyle(DesignTokens.color(.ink1, scheme: colorScheme))
        .padding(DesignTokens.Spacing.lg)
        .presentationCompactAdaptation(.popover)
      }
    }
  }
}

private struct BadgeChrome: View {
  var text: String
  var tone: DesignTokens.ColorName
  var identifier: String
  var label: String
  @PaletteScheme private var colorScheme

  var body: some View {
    Text(text)
      .font(DesignTokens.font(.label))
      .foregroundStyle(DesignTokens.color(tone, scheme: colorScheme))
      .padding(.horizontal, 6)
      .padding(.vertical, 2)
      .background { Capsule().fill(DesignTokens.color(.surface3, scheme: colorScheme)) }
      .fixedSize(horizontal: true, vertical: false)
      .accessibilityLabel(label)
      .accessibilityIdentifier(identifier)
  }
}
