import SwiftUI

/// Asks for a new workout title; Save hands back the typed text.
struct WorkoutRenamePrompt: ViewModifier {
  @Binding var isPresented: Bool
  @Binding var text: String
  let save: (String) -> Void

  func body(content: Content) -> some View {
    content.alert(SessionPromptCopy.renameTitle, isPresented: $isPresented) {
      TextField(ActiveCopy.title, text: $text)
        .accessibilityIdentifier("active-rename-field")
      Button(SessionPromptCopy.cancel, role: .cancel) {}
      Button(SessionPromptCopy.save) { save(text) }
        .disabled(WorkoutTitleHeading.sanitize(text) == nil)
        .accessibilityIdentifier("active-rename-save")
    }
  }
}

/// Finishing drops planned rows that were never logged, so it asks first.
struct FinishConfirmPrompt: ViewModifier {
  @Binding var isPresented: Bool
  let unlogged: Int
  let finish: () -> Void

  func body(content: Content) -> some View {
    content.confirmationDialog(
      SessionPromptCopy.finishTitle, isPresented: $isPresented, titleVisibility: .visible
    ) {
      Button(SessionPromptCopy.finish, action: finish)
        .accessibilityIdentifier("active-finish-confirm")
      Button(SessionPromptCopy.cancel, role: .cancel) {}
    } message: {
      Text(SessionPromptCopy.discarded(unlogged))
    }
  }
}

enum SessionPromptCopy {
  static let renameTitle = String(localized: "Rename workout")
  static let save = String(localized: "Save")
  static let cancel = String(localized: "Cancel")
  static let finishTitle = String(localized: "Finish workout?")
  static let finish = String(localized: "Finish")

  static func discarded(_ count: Int) -> String {
    count == 1
      ? String(localized: "1 unlogged set will be discarded.")
      : String(localized: "\(count) unlogged sets will be discarded.")
  }
}
