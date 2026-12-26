import SwiftUI

@MainActor @Observable final class InProgressPrompt {
  private(set) var showsChoices = false
  private(set) var showsDiscardConfirmation = false
  private var discardedPath: String?

  func requestNewWorkout(hasActiveWorkout: Bool, path: String? = nil) -> Bool {
    if let path, path != discardedPath {
      discardedPath = nil
    }
    let discarded = path != nil && path == discardedPath
    showsChoices = hasActiveWorkout && !discarded
    return !showsChoices
  }

  func chooseDiscard() {
    showsChoices = false
    showsDiscardConfirmation = true
  }

  func dismissChoices() { showsChoices = false }

  func dismissDiscardConfirmation() { showsDiscardConfirmation = false }

  func cancel() {
    showsChoices = false
    showsDiscardConfirmation = false
  }

  func confirmDiscard() -> Bool {
    guard showsDiscardConfirmation else { return false }
    showsDiscardConfirmation = false
    return true
  }

  func noteDiscarded(_ path: String?) {
    discardedPath = path
    showsChoices = false
    showsDiscardConfirmation = false
  }
}

struct WorkoutActions: ViewModifier {
  @ObservedObject var model: ActiveWorkoutModel
  @Binding var showsSessionNote: Bool
  let discard: @MainActor (WorkoutDiscardScope) async -> Void
  @PaletteScheme private var colorScheme
  @State private var asksToDiscard = false

  func body(content: Content) -> some View {
    content
      .toolbar {
        if model.hasWorkout {
          ToolbarItem(placement: .topBarTrailing) { menu }
        }
      }
      .sheet(isPresented: $showsSessionNote) {
        SessionNoteEditor(note: model.sessionNote ?? "") {
          await model.updateWorkoutHeader(.note($0))
        }
      }
      .confirmationDialog(
        DiscardCopy.title, isPresented: $asksToDiscard, titleVisibility: .visible
      ) {
        Button("Discard workout", role: .destructive) {
          Task { @MainActor in await discard(.includingLoggedSets) }
        }
        Button("Cancel", role: .cancel) {}
      } message: {
        Text(DiscardCopy.message)
      }
  }

  private var menu: some View {
    Menu {
      if model.canEditWorkoutHeader {
        let title = model.sessionNote == nil ? String(localized: "Add session note") : String(localized: "Edit session note")
        Button(title, systemImage: "note.text") {
          ModalHandoff.afterMenu { showsSessionNote = true }
        }
        .disabled(model.setTimer.blocksEntry)
        .accessibilityIdentifier("active-session-note-action")
      }
      Button("Discard workout", systemImage: "trash", role: .destructive) {
        // WORKAROUND: Yield past menu dismissal so the confirmation dialog is not dropped.
        Task { @MainActor in
          await Task.yield()
          if model.hasLoggedSets {
            asksToDiscard = true
          } else {
            await discard(.emptyOnly)
          }
        }
      }
    } label: {
      Image(systemName: "ellipsis")
        .foregroundStyle(DesignTokens.color(.ink1, scheme: colorScheme))
        .frame(minWidth: 44, minHeight: 44)
        .contentShape(Rectangle())
    }
    .disabled(model.phase == .savingFirstSet)
    .tint(DesignTokens.color(.ink1, scheme: colorScheme))
    .accessibilityLabel("More actions")
  }
}

/// iPhone shows these dialogs as popovers, which hide the title unless it is made visible.
enum DiscardCopy {
  static let title = String(localized: "Discard workout?")
  static let message = String(localized: "The sets logged in this workout will be removed.")
}

enum WorkoutDiscardScope {
  case emptyOnly
  case includingLoggedSets
}
