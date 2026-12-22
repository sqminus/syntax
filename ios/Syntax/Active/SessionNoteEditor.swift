import SwiftUI

struct SessionNoteEditor: View {
  @State var note: String
  var reload: (() async -> String?)? = nil
  let save: (String) async -> EditAcknowledgement

  @PaletteScheme private var colorScheme
  @Environment(\.dismiss) private var dismiss
  @State private var status = EditAcknowledgement.idle
  @State private var saving = false

  var body: some View {
    NavigationStack {
      VStack(alignment: .leading, spacing: DesignTokens.Spacing.sm) {
        TextField("Session note", text: $note, axis: .vertical)
          .lineLimit(4...10)
          .font(DesignTokens.font(.body))
          .syntaxSearchField()
          .accessibilityIdentifier("session-note-input")
        if status != .idle {
          Text(status.statusContent.message)
            .font(DesignTokens.font(.caption))
            .foregroundStyle(DesignTokens.color(.red, scheme: colorScheme))
        }
        if case .conflict = status, let reload {
          Button("Reload") { Task { await reloadNote(reload) } }
            .buttonStyle(.syntaxSecondary(fullWidth: false))
            .disabled(saving)
        }
        if !note.isEmpty {
          Button("Clear note") { note = "" }
            .buttonStyle(.syntaxSecondary(fullWidth: false))
        }
        Spacer(minLength: 0)
      }
      .padding(DesignTokens.Spacing.lg)
      .syntaxScreenBackground(colorScheme)
      .navigationTitle("Edit session note")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Cancel") { dismiss() }.disabled(saving)
        }
        ToolbarItem(placement: .confirmationAction) {
          Button("Save") { Task { await submit() } }.disabled(saving)
        }
      }
    }
    .interactiveDismissDisabled(saving)
    .presentationDetents([.medium, .large])
  }

  private func reloadNote(_ reload: () async -> String?) async {
    saving = true
    defer { saving = false }
    if let latest = await reload() {
      note = latest
      status = .idle
    }
  }

  private func submit() async {
    saving = true
    defer { saving = false }
    status = await save(note)
    if status.isSaved { dismiss() }
  }
}

struct SessionNoteControl: View {
  let note: String?
  let canEdit: Bool
  let id: String
  var reload: (() async -> String?)? = nil
  let save: (String) async -> EditAcknowledgement

  @Environment(GymKeypadState.self) private var keypad: GymKeypadState?
  @State private var isEditing = false

  var body: some View {
    Group {
      if let note {
        Button(action: openEditor) {
          WorkoutNoteCard(note: note)
        }
        .buttonStyle(.plain)
        .disabled(!canEdit)
        .accessibilityHint(canEdit ? "Edit session note" : "")
      } else if canEdit {
        Button("Add session note", systemImage: "note.text", action: openEditor)
          .buttonStyle(.syntaxSecondary(fullWidth: false))
      }
    }
    .accessibilityIdentifier(id)
    .sheet(isPresented: $isEditing) {
      SessionNoteEditor(note: note ?? "", reload: reload, save: save)
    }
  }

  private func openEditor() {
    keypad?.dismiss()
    isEditing = true
  }
}
