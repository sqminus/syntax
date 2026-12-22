import SwiftUI

struct LibraryCustomEditSheet: View {
  let exercise: CatalogExercise
  let onEdited: (CatalogExercise) -> Void

  @Environment(\.workoutVault) private var vault
  @Environment(\.dismiss) private var dismiss
  @State private var edit: CustomExerciseEdit?
  @State private var failed = false

  var body: some View {
    NavigationStack {
      Group {
        if let edit {
          CreateExerciseView(edit: edit) { updated in
            onEdited(updated)
            dismiss()
          }
        } else if failed {
          ContentUnavailableView("Could not load exercise", systemImage: "exclamationmark.circle")
        } else {
          ProgressView()
        }
      }
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
      }
      .task {
        if let vault { edit = await CustomExerciseStore.loadEdit(for: exercise, from: vault) }
        failed = edit == nil
      }
    }
  }
}
