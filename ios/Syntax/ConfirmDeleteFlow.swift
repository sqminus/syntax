import SwiftUI

/// Words for one confirm-then-delete flow.
struct DeleteCopy: Equatable {
  var action: String
  var confirmTitle: String
  var failureTitle: String
  var identifier: String

  static let routine = DeleteCopy(
    action: "Delete routine",
    confirmTitle: "Delete routine?",
    failureTitle: "Routine not deleted",
    identifier: "routine-delete")

  static let exercise = DeleteCopy(
    action: "Delete exercise",
    confirmTitle: "Delete exercise?",
    failureTitle: "Exercise not deleted",
    identifier: "exercise-delete")
}

/// Confirms, deletes, and reports a failure for the item named in `pending`.
struct ConfirmDeleteFlow: ViewModifier {
  let copy: DeleteCopy
  @Binding var pending: String?
  let perform: @MainActor (String) async -> HistoryDeleteOutcome
  var onDeleted: () -> Void = {}

  @State private var failure: String?

  func body(content: Content) -> some View {
    content
      .confirmationDialog(
        copy.confirmTitle,
        isPresented: isConfirming,
        titleVisibility: .visible,
        presenting: pending
      ) { item in
        Button(copy.action, role: .destructive) {
          Task { await delete(item) }
        }
        .accessibilityIdentifier("\(copy.identifier)-confirm")
        Button(HistoryDeleteCopy.cancel, role: .cancel) {}
      }
      .alert(copy.failureTitle, isPresented: isFailing, presenting: failure) { _ in
        Button(HistoryDeleteCopy.ok, role: .cancel) {}
      } message: { message in
        Text(message)
      }
  }

  private var isConfirming: Binding<Bool> {
    Binding(get: { pending != nil }, set: { if !$0 { pending = nil } })
  }

  private var isFailing: Binding<Bool> {
    Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })
  }

  @MainActor
  private func delete(_ item: String) async {
    pending = nil
    switch await perform(item) {
    case .deleted:
      onDeleted()
    case .failed(let message):
      await ModalHandoff.waitForAlertDismissal()
      failure = message
    }
  }
}

extension View {
  func confirmDeleteFlow(
    _ copy: DeleteCopy,
    pending: Binding<String?>,
    perform: @escaping @MainActor (String) async -> HistoryDeleteOutcome,
    onDeleted: @escaping () -> Void = {}
  ) -> some View {
    modifier(
      ConfirmDeleteFlow(copy: copy, pending: pending, perform: perform, onDeleted: onDeleted))
  }
}
