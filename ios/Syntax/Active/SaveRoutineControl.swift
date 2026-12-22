import SwiftUI

struct SaveRoutineControl: View {
  let exercises: [NextWorkoutExercise]
  var defaultName: String = ""
  var onSaved: (String) -> Void

  @PaletteScheme private var colorScheme
  @State private var asksForName = false
  @State private var savedSlug: String?

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      saveButton
      if let savedSlug {
        savedLine(savedSlug)
      }
    }
    .modifier(
      RoutineSavePrompt(exercises: exercises, defaultName: defaultName, isPresented: $asksForName) {
        savedSlug = $0
        onSaved($0)
      }
    )
  }

  private var saveButton: some View {
    Button {
      asksForName = true
    } label: {
      Label(savedSlug == nil ? "Save as routine" : "Saved as routine", systemImage: saveIcon)
    }
    .buttonStyle(.syntaxSecondary(fullWidth: true))
    .disabled(savedSlug != nil || exercises.isEmpty)
    .accessibilityIdentifier("save-routine")
  }

  private var saveIcon: String {
    savedSlug == nil ? "square.and.arrow.down" : "checkmark"
  }

  private func savedLine(_ slug: String) -> some View {
    Text(RoutineSaveCopy.saved(slug))
      .font(DesignTokens.font(.body))
      .foregroundStyle(DesignTokens.color(.ink2, scheme: colorScheme))
      .accessibilityIdentifier("routine-saved")
  }

}

struct RoutineSavePrompt: ViewModifier {
  let exercises: [NextWorkoutExercise]
  let defaultName: String
  @Binding var isPresented: Bool
  var reportsSuccess = false
  var onSaved: (String) -> Void

  @Environment(\.workoutVault) private var vault
  @State private var name = ""
  @State private var isSaving = false
  @State private var outcome: RoutineSaveOutcome?

  func body(content: Content) -> some View {
    content
      .onChange(of: isPresented) { _, presented in
        if presented { name = defaultName }
      }
      .alert(RoutineSaveCopy.title, isPresented: $isPresented) {
        TextField(RoutineSaveCopy.nameField, text: $name)
        Button(RoutineSaveCopy.save) {
          Task { await save(.create(name: name, exercises: exercises)) }
        }
        .disabled(isSaving || name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        Button(RoutineSaveCopy.cancel, role: .cancel) {}
      }
      .modifier(RoutineSaveResultAlert(outcome: $outcome) { await save(.replace($0)) })
  }

  private func save(_ request: RoutineSaveRequest) async {
    guard !isSaving else { return }
    isSaving = true
    defer { isSaving = false }
    let result = await RoutineSave.perform(request, vault: vault)
    if case .saved(let slug) = result {
      onSaved(slug)
      guard reportsSuccess else { return }
    }
    await ModalHandoff.waitForAlertDismissal()
    outcome = result
  }

}

struct RoutineSaveResultAlert: ViewModifier {
  @Binding var outcome: RoutineSaveOutcome?
  let replace: @MainActor (RoutineReplacement) async -> Void

  func body(content: Content) -> some View {
    content.alert(outcome?.title ?? "", isPresented: showsResult, presenting: outcome) { result in
      if case .conflict(let replacement) = result {
        Button(RoutineSaveCopy.replace, role: .destructive) {
          Task { await replace(replacement) }
        }
        Button(RoutineSaveCopy.cancel, role: .cancel) {}
      } else {
        Button(RoutineSaveCopy.ok, role: .cancel) {}
      }
    } message: { result in
      Text(result.message)
    }
  }

  private var showsResult: Binding<Bool> {
    Binding(
      get: { outcome != nil },
      set: { if !$0 { outcome = nil } }
    )
  }
}
