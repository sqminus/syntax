import SwiftUI

enum HistoryDetailActionCopy {
  static let repeatTitle = String(localized: "Repeat")
  static let edit = String(localized: "Edit")
  static let saveRoutine = String(localized: "Save routine")
}

/// Which visible actions a saved workout offers.
struct HistoryDetailAvailability: Equatable {
  var canRepeat = false
  var canEdit = false
  var canSaveRoutine = false
  var canDelete = false

  var isEmpty: Bool { !(canRepeat || canEdit || canSaveRoutine || canDelete) }

  /// Delete stays offered for read-only and unreadable files: removing them is the only fix.
  static func make(
    workout: HistoryWorkout?, repeats: Bool, edits: Bool, deletes: Bool
  ) -> HistoryDetailAvailability {
    HistoryDetailAvailability(
      canRepeat: repeats && workout?.repeatPlan != nil,
      canEdit: edits && workout?.isEditable == true,
      canSaveRoutine: !(workout?.routineExerciseNames.isEmpty ?? true),
      canDelete: deletes
    )
  }
}

/// Quick actions shown under the workout summary.
struct HistoryDetailActionBar: View {
  let fileName: String
  let title: String
  @Binding var routineRequest: HistoryRoutineRequest?
  @Binding var editRequest: HistoryEditRequest?

  @Environment(\.historyWorkoutActions) private var actions

  var body: some View {
    let available = availability
    if !available.isEmpty {
      SyntaxActionBar {
        if available.canRepeat { repeatButton }
        if available.canEdit {
          Button(HistoryDetailActionCopy.edit, systemImage: "pencil") {
            editRequest = HistoryEditRequest(fileName: fileName)
          }
          .accessibilityIdentifier("history-detail-action-edit")
        }
        if available.canSaveRoutine {
          Button(HistoryDetailActionCopy.saveRoutine, systemImage: "square.and.arrow.down") {
            routineRequest = HistoryRoutineRequest(fileName: fileName, title: title)
          }
          .accessibilityIdentifier("history-detail-action-save-routine")
        }
      }
    }
  }

  private var workout: HistoryWorkout? { actions?.workout(fileName) }

  private var availability: HistoryDetailAvailability {
    .make(
      workout: workout, repeats: actions?.repeatWorkout != nil, edits: actions?.makeEditor != nil,
      deletes: false)
  }

  private var repeatButton: some View {
    Button(HistoryDetailActionCopy.repeatTitle, systemImage: "arrow.counterclockwise") {
      if let plan = workout?.repeatPlan { actions?.repeatWorkout?(plan) }
    }
    .accessibilityIdentifier("history-detail-action-repeat")
  }
}
