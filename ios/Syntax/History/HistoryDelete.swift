import SwiftUI

enum HistoryDeleteCopy {
  static let action = "Delete workout"
  static let confirmTitle = "Delete workout?"
  static let failureTitle = "Workout not deleted"
  static let cancel = "Cancel"
  static let ok = "OK"
  static let noVault = "Not deleted. Choose a vault first."

  static func message(for result: VaultDeleteResult) -> String? {
    switch result {
    case .success(.deleted), .success(.missingFile):
      nil
    case .failure(.readOnlyProvider):
      "Not deleted. This folder is read-only, so Syntax can't change it."
    case .failure(.missingFolder), .failure(.staleBookmark):
      "Not deleted. Syntax lost access to this folder. Choose it again in Settings."
    case .failure(.timedOut):
      "Not deleted. The folder took too long to respond. Check iCloud, then try again."
    case .failure(.cancelled):
      "Not deleted. The delete was interrupted. Try again."
    case .failure, .success(.changed):
      "Not deleted. The file couldn't be removed. Try again."
    }
  }
}

enum HistoryDeleteOutcome: Equatable {
  case deleted
  case failed(String)
}

/// Removes `workouts/<fileName>` under a vault root.
typealias HistoryWorkoutDeleter =
  @Sendable (_ relativePath: String, _ root: URL) async ->
  VaultDeleteResult

/// Set by `HistoryListView` so every pushed History screen deletes through one model.
struct HistoryDeleteAction {
  let perform: @MainActor (String) async -> HistoryDeleteOutcome
}

private struct HistoryDeleteKey: EnvironmentKey {
  static let defaultValue: HistoryDeleteAction? = nil
}

extension EnvironmentValues {
  var historyDelete: HistoryDeleteAction? {
    get { self[HistoryDeleteKey.self] }
    set { self[HistoryDeleteKey.self] = newValue }
  }
}

/// Confirms, deletes, and reports a failure for the workout named in `pending`.
struct HistoryDeleteFlow: ViewModifier {
  @Binding var pending: String?
  var onDeleted: () -> Void = {}

  @Environment(\.historyDelete) private var action
  @State private var failure: String?

  func body(content: Content) -> some View {
    content
      .confirmationDialog(
        HistoryDeleteCopy.confirmTitle,
        isPresented: isConfirming,
        titleVisibility: .visible,
        presenting: pending
      ) { fileName in
        Button(HistoryDeleteCopy.action, role: .destructive) {
          Task { await delete(fileName) }
        }
        .accessibilityIdentifier("history-delete-confirm")
        Button(HistoryDeleteCopy.cancel, role: .cancel) {}
      }
      .alert(HistoryDeleteCopy.failureTitle, isPresented: isFailing, presenting: failure) { _ in
        Button(HistoryDeleteCopy.ok, role: .cancel) {}
      } message: { message in
        Text(message)
      }
  }

  private var isConfirming: Binding<Bool> {
    Binding(
      get: { pending != nil },
      set: { if !$0 { pending = nil } }
    )
  }

  private var isFailing: Binding<Bool> {
    Binding(
      get: { failure != nil },
      set: { if !$0 { failure = nil } }
    )
  }

  @MainActor
  private func delete(_ fileName: String) async {
    pending = nil
    guard let action else {
      await ModalHandoff.waitForAlertDismissal()
      failure = HistoryDeleteCopy.noVault
      return
    }
    switch await action.perform(fileName) {
    case .deleted:
      onDeleted()
    case .failed(let message):
      await ModalHandoff.waitForAlertDismissal()
      failure = message
    }
  }
}

extension View {
  func historyDeleteFlow(pending: Binding<String?>, onDeleted: @escaping () -> Void = {})
    -> some View
  {
    modifier(HistoryDeleteFlow(pending: pending, onDeleted: onDeleted))
  }
}
