import SwiftUI

struct TrainDiscardDialogs: ViewModifier {
  let prompt: InProgressPrompt
  let presentation: ActiveWorkoutPresentation
  @Binding var pendingStart: TrainStartChoice?
  let hasLoggedSets: () -> Bool
  let discard: @MainActor (WorkoutDiscardScope) async -> Void
  @State private var advancingToDiscard = false
  @State private var confirmingDiscard = false

  /// One dialog with two steps, so the second never stacks on the first while it dismisses.
  private enum Step {
    case choices
    case confirmDiscard
  }

  private var step: Step? {
    if prompt.showsChoices { return .choices }
    if prompt.showsDiscardConfirmation { return .confirmDiscard }
    return nil
  }

  func body(content: Content) -> some View {
    content
      .confirmationDialog(
        step == .confirmDiscard ? DiscardCopy.title : String(localized: "Workout in progress"),
        isPresented: Binding(get: { step != nil }, set: { if !$0 { closeStep() } }),
        titleVisibility: .visible,
        presenting: step
      ) { shown in
        switch shown {
        case .choices: choiceButtons
        case .confirmDiscard: discardButtons
        }
      } message: { shown in
        if shown == .confirmDiscard { Text(DiscardCopy.message) }
      }
  }

  private func closeStep() {
    switch step {
    case .choices:
      prompt.dismissChoices()
      if !advancingToDiscard { pendingStart = nil }
    case .confirmDiscard:
      prompt.dismissDiscardConfirmation()
      if !confirmingDiscard { pendingStart = nil }
    case nil:
      break
    }
  }

  @ViewBuilder
  private var choiceButtons: some View {
    Button("Continue") {
      advancingToDiscard = false
      pendingStart = nil
      prompt.dismissChoices()
      ModalHandoff.afterAlert { presentation.isPresented = true }
    }
    Button("Discard and start new", role: .destructive) { discardAndStartNew() }
    Button("Cancel", role: .cancel) {
      advancingToDiscard = false
      pendingStart = nil
      prompt.cancel()
    }
  }

  @ViewBuilder
  private var discardButtons: some View {
    Button("Discard workout", role: .destructive) {
      guard prompt.confirmDiscard() else { return }
      confirmingDiscard = true
      Task { @MainActor in
        await discard(.includingLoggedSets)
        confirmingDiscard = false
      }
    }
    Button("Cancel", role: .cancel) {
      confirmingDiscard = false
      pendingStart = nil
      prompt.dismissDiscardConfirmation()
    }
  }

  private func discardAndStartNew() {
    advancingToDiscard = true
    prompt.dismissChoices()
    if !hasLoggedSets() {
      Task { @MainActor in
        await discard(.emptyOnly)
        advancingToDiscard = false
      }
      return
    }
    ModalHandoff.afterAlert {
      prompt.chooseDiscard()
      advancingToDiscard = false
    }
  }
}

struct WorkoutDiscardFailure {
  let message: String
  let startNew: Bool
  let scope: WorkoutDiscardScope
}

struct WorkoutDiscardErrorAlert: ViewModifier {
  @Binding var failure: WorkoutDiscardFailure?
  let isVisible: Bool
  let retry: @MainActor (Bool, WorkoutDiscardScope, Bool) async -> Void

  func body(content: Content) -> some View {
    content.alert(
      "Could not discard workout",
      isPresented: Binding(
        get: { isVisible && failure != nil },
        set: { if !$0 && isVisible { failure = nil } }),
      presenting: failure
    ) { failure in
      Button("Try Again") {
        Task { await retry(failure.startNew, failure.scope, false) }
      }
      Button("Force clear session", role: .destructive) {
        Task { await retry(failure.startNew, failure.scope, true) }
      }
      Button("Cancel", role: .cancel) {}
    } message: { failure in
      Text(
        failure.message + " Force clearing closes the session.")
    }
  }
}
