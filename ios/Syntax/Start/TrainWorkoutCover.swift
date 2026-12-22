import SwiftUI

struct TrainWorkoutCover: View {
  let finishModel: WorkoutFinishModel?
  let current: ActiveWorkoutModel?
  let existingPath: String?
  let history: ExerciseHistoryIndex
  let done: () -> Void
  let repeatWorkout: (RepeatLastPlan) -> Void
  let routineSaved: (String) -> Void
  let discard: (WorkoutDiscardScope) async -> Void

  var body: some View {
    NavigationStack {
      if let finishModel, let summary = finishModel.summary {
        WorkoutSummaryView(
          title: finishModel.title, exercises: summary, duration: finishModel.duration,
          done: done, priorBests: finishModel.priorBests ?? history.bestsByName,
          onRoutineSaved: routineSaved,
          repeatWorkout: finishModel.repeatPlan.map { plan in { repeatWorkout(plan) } }
        )
        .environment(\.workoutFinish, finishModel)
        .modifier(SnapshotAppearMarker(screen: .summary))
        .overlay(alignment: .topLeading) {
          if EmptyVaultLaunch.isEnabled { SavedWorkoutProbe() }
        }
      } else if let current {
        ActiveWorkoutView(model: current, existingPath: existingPath, discard: discard)
          .environment(\.workoutFinish, finishModel)
          .environment(history)
      }
    }
  }
}

struct WorkoutStartAlert: ViewModifier {
  @Binding var message: String?
  let isVisible: Bool

  func body(content: Content) -> some View {
    content.alert(
      "Could not start workout",
      isPresented: Binding(
        get: { isVisible && message != nil },
        set: { if isVisible && !$0 { message = nil } }),
      actions: { Button("OK", role: .cancel) {} },
      message: { Text(message ?? "") }
    )
  }
}
