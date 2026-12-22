import SwiftUI

struct SnapshotActiveEntry: ViewModifier {
  var model: ExerciseFocusModel
  var index: Int
  var kind: SetTableKind

  @Environment(GymKeypadState.self) private var keypad: GymKeypadState?
  @Environment(\.startSetTimer) private var startSetTimer

  func body(content: Content) -> some View {
    #if DEBUG
      content.task {
        guard model.state(at: index) == .current else { return }
        switch (SnapshotLaunch.screen, kind) {
        case (.activeSetTimer, .timed):
          model.updateDraft(at: index) { $0.duration = "0:03" }
          startSetTimer?(model, index)
        case (.activeRestKeypad, .load):
          model.updateDraft(at: index) { $0.reps = "" }
          keypad?.focus(.weight(index), in: model)
        default:
          break
        }
      }
    #else
      content
    #endif
  }

  #if DEBUG
    static func startChoice(routineName: String?) -> TrainStartChoice? {
      if SnapshotLaunch.screen == .activeSetTimer {
        let routine = RoutineFile(title: "Timed Holds", exerciseNames: ["Plank"])
        return .routine(routine.title, routine)
      }
      return routineName.map { .routine($0) }
    }
  #endif
}
