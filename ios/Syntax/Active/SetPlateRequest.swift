import Foundation

struct SetPlateRequest: Identifiable {
  let id = UUID()
  let weight: Double?
  let unit: WeightUnit
  let apply: @MainActor (PlateBreakdown) -> Void

  @MainActor
  init?(field: FocusField?, focus: ExerciseFocusModel?) {
    guard case .weight(let row) = field, let focus else { return nil }
    let draft = focus.draft(at: row)
    guard !draft.bodyweight else { return nil }
    weight = PlateCalculator.parse(draft.weight)
    unit = draft.unit == .lbs ? .pounds : .kilograms
    let exercise = focus.exercise
    let editing = focus.editingIndex
    apply = { [weak focus] breakdown in
      guard let focus, focus.exercise == exercise, focus.editingIndex == editing else { return }
      focus.updateDraft(at: row) {
        $0.weight = WeightText.format(breakdown.loaded)
        $0.unit = breakdown.unit == .pounds ? .lbs : .kg
      }
    }
  }
}
