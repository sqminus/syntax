import SwiftUI

enum HistoryEditCopy {
  static let editWorkout = "Edit workout"
  static let done = "Done"
  static let renameHint = "Renames this workout"
}

extension HistoryWorkout {
  /// Unreadable and read-only files stay as they are; only a clean parse can be edited.
  var isEditable: Bool {
    guard let parsed else { return false }
    return parsed.editability != .readOnly
  }
}

struct HistoryEditRequest: Identifiable, Equatable {
  let fileName: String
  var id: String { fileName }
  var relativePath: String { "workouts/\(fileName)" }
}

/// Presents the saved-workout editor, then reloads History before `onFinished` runs.
struct HistoryEditFlow: ViewModifier {
  @Binding var request: HistoryEditRequest?
  var onFinished: @MainActor () -> Void = {}

  @State private var pendingFileName: String?
  @State private var changed = false
  @Environment(\.historyWorkoutActions) private var actions
  @PaletteScheme private var colorScheme

  func body(content: Content) -> some View {
    content
      .onChange(of: request) { _, new in
        guard let new else { return }
        guard actions?.makeEditor != nil else {
          request = nil
          return
        }
        pendingFileName = new.fileName
      }
      .fullScreenCover(item: $request, onDismiss: finish) { pending in
        if let makeEditor = actions?.makeEditor {
          NavigationStack {
            HistoryEditWorkoutView(
              makeModel: makeEditor, relativePath: pending.relativePath,
              changed: { changed = true }
            ) {
              request = nil
            }
          }
        } else {
          unavailable
        }
      }
  }

  private var unavailable: some View {
    VStack(spacing: DesignTokens.Spacing.md) {
      Text("Could not open this workout.")
        .font(DesignTokens.font(.body))
        .foregroundStyle(DesignTokens.color(.ink2, scheme: colorScheme))
      Button(HistoryEditCopy.done) { request = nil }
        .buttonStyle(.syntaxSecondary(fullWidth: false))
        .accessibilityIdentifier("history-edit-done")
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .syntaxScreenBackground(colorScheme)
  }

  private func finish() {
    let fileName = pendingFileName
    pendingFileName = nil
    let changed = changed
    self.changed = false
    let actions = actions
    Task { @MainActor in
      if let fileName { await actions?.reload(changed ? fileName : nil) }
      onFinished()
    }
  }
}

extension View {
  func historyEditFlow(
    request: Binding<HistoryEditRequest?>, onFinished: @escaping @MainActor () -> Void = {}
  ) -> some View {
    modifier(HistoryEditFlow(request: request, onFinished: onFinished))
  }
}
