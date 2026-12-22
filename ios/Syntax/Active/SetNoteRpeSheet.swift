import SwiftUI

/// RPE and a short note for one set, kept off the row so the set table stays one line tall.
struct SetNoteRpeSheet: View {
  var setNumber: Int
  var initial: SetAnnotation
  var save: (SetAnnotation) async -> Bool

  @PaletteScheme private var colorScheme
  @Environment(\.dismiss) private var dismiss
  @State private var rpe = ""
  @State private var note = ""
  @State private var saving = false
  @State private var failed = false

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.lg) {
          section("RPE") { rpeGrid }
          section(String(localized: "Note")) { noteField }
          if failed {
            Text("Couldn't save this set.")
              .font(DesignTokens.font(.caption))
              .foregroundStyle(DesignTokens.color(.red, scheme: colorScheme))
          }
        }
        .padding(DesignTokens.Spacing.lg)
      }
      .scrollDismissesKeyboard(.interactively)
      .syntaxScreenBackground(colorScheme)
      .navigationTitle("Set \(setNumber)")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar { toolbar }
    }
    .presentationDetents([.medium, .large])
    .onAppear {
      rpe = initial.rpe
      note = initial.note
    }
    .accessibilityIdentifier("set-note-rpe-sheet")
  }

  @ToolbarContentBuilder
  private var toolbar: some ToolbarContent {
    ToolbarItem(placement: .topBarLeading) {
      Button("Cancel") { dismiss() }
        .foregroundStyle(DesignTokens.color(.ink1, scheme: colorScheme))
        .tint(DesignTokens.color(.ink1, scheme: colorScheme))
        .accessibilityIdentifier("set-note-rpe-cancel")
    }
    ToolbarItem(placement: .topBarTrailing) {
      Button("Save") { Task { await commit() } }
        .font(DesignTokens.font(.label))
        .foregroundStyle(DesignTokens.color(.ink1, scheme: colorScheme))
        .tint(DesignTokens.color(.ink1, scheme: colorScheme))
        .disabled(saving)
        .accessibilityIdentifier("set-note-rpe-save")
    }
  }

  private var rpeGrid: some View {
    let columns = Array(
      repeating: GridItem(.flexible(), spacing: DesignTokens.Spacing.sm), count: 5)
    return LazyVGrid(columns: columns, spacing: DesignTokens.Spacing.sm) {
      rpeButton(title: String(localized: "None"), value: "")
      ForEach(SetAnnotation.rpeChoices, id: \.self) { value in
        rpeButton(title: value, value: value)
      }
    }
  }

  private func rpeButton(title: String, value: String) -> some View {
    let selected = Self.matches(rpe, value)
    return Button {
      rpe = value
    } label: {
      Text(title)
        .font(DesignTokens.font(.numeric))
        .lineLimit(1)
        .minimumScaleFactor(0.75)
        .foregroundStyle(DesignTokens.color(selected ? .onAccent : .ink1, scheme: colorScheme))
        .frame(maxWidth: .infinity, minHeight: 40)
        .background(
          RoundedRectangle(cornerRadius: DesignTokens.radius(.control), style: .continuous)
            .fill(DesignTokens.color(selected ? .accent : .surface2, scheme: colorScheme))
        )
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel(value.isEmpty ? String(localized: "No RPE") : "RPE \(value)")
    .accessibilityAddTraits(selected ? .isSelected : [])
    .accessibilityIdentifier("set-rpe-\(value.isEmpty ? "none" : value)")
  }

  private var noteField: some View {
    TextField("Note (e.g. paused, felt light)", text: $note)
      .textFieldStyle(.plain)
      .font(DesignTokens.font(.body))
      .foregroundStyle(DesignTokens.color(.ink1, scheme: colorScheme))
      .textInputAutocapitalization(.sentences)
      .submitLabel(.done)
      .padding(DesignTokens.Spacing.md)
      .background(
        RoundedRectangle(cornerRadius: 12, style: .continuous)
          .fill(DesignTokens.color(.surface2, scheme: colorScheme))
      )
      .accessibilityIdentifier("set-note-field")
  }

  private func section(_ title: String, @ViewBuilder content: () -> some View) -> some View {
    VStack(alignment: .leading, spacing: DesignTokens.Spacing.sm) {
      Text(title)
        .font(DesignTokens.font(.label))
        .foregroundStyle(DesignTokens.color(.ink2, scheme: colorScheme))
      content()
    }
  }

  private func commit() async {
    saving = true
    defer { saving = false }
    if await save(SetAnnotation(rpe: rpe, note: note)) {
      dismiss()
    } else {
      failed = true
    }
  }

  /// "8.0" read back from a file is the same choice as "8".
  static func matches(_ current: String, _ choice: String) -> Bool {
    let trimmed = current.trimmingCharacters(in: .whitespacesAndNewlines)
    if trimmed.isEmpty || choice.isEmpty { return trimmed == choice }
    guard let left = Double(trimmed), let right = Double(choice) else { return trimmed == choice }
    return left == right
  }
}
