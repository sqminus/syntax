import SwiftUI

/// A sheet an exercise card asks its screen to present. Cards live in a `ForEach`,
/// so the screen owns the only sheet slot and rows never stack presenters.
enum ExerciseCardSheet: Identifiable {
  case replace(ExerciseRecord)
  case guide(name: String, history: ExerciseHistoryIndex, exercise: CatalogExercise?)
  case records(name: String, history: ExerciseHistoryIndex, exercise: CatalogExercise?)
  case plates(weight: Double?, unit: WeightUnit)

  var id: String {
    switch self {
    case .replace(let exercise): "replace-\(exercise.index)"
    case .guide(let name, _, _): "guide-\(name)"
    case .records(let name, _, _): "records-\(name)"
    case .plates: "plates"
    }
  }
}

extension EnvironmentValues {
  @Entry var presentExerciseSheet: ((ExerciseCardSheet) -> Void)? = nil
}

struct ExerciseCardSheetView<Editor: ExerciseEditing>: View {
  let sheet: ExerciseCardSheet
  @ObservedObject var model: Editor
  let close: () -> Void

  @Environment(\.workoutVault) private var vault
  @State private var query = ""

  var body: some View {
    switch sheet {
    case .replace(let source):
      AddExerciseSheet(query: $query, replacing: source.name) { names in
        guard let name = names.first else { return }
        close()
        Task { await model.replaceExercise(source, with: name, vault: vault) }
      }
    case .guide(let name, let history, let exercise):
      ExerciseGuideSheet(name: name, history: history, exercise: exercise)
    case .records(let name, let history, let exercise):
      ExerciseRecordsSheet(name: name, history: history, exercise: exercise)
    case .plates(let weight, let unit):
      PlateCalculatorSheet(initialWeight: weight, unit: unit)
    }
  }
}
