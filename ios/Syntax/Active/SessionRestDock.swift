import SwiftUI

@MainActor
enum RestFeedbackBridge {
  enum Event { case appeared, acknowledgementChanged }

  static func adopt(
    model: ActiveWorkoutModel, timer: RestTimerModel, for event: Event,
    inForeground: Bool = true
  ) async {
    if case .acknowledgementChanged = event {
      guard model.acknowledgement.isSaved else { return }
    }
    guard let session = model.session, let deadline = session.restDeadline,
      deadline + WorkoutActivityState.handoffDuration > .now
    else {
      if timer.promptDeadline != nil { await timer.skip() }
      return
    }
    let index = session.restExerciseIndex ?? model.draft.exerciseIndex
    let exercise = model.document?.exercises.first { $0.index == index }
    await timer.adopt(
      deadline: deadline, exercise: exercise?.name ?? "",
      totalSeconds: model.liveRestInterval?.totalSeconds, inForeground: inForeground)
  }
}

struct SessionRestDock: View {
  @ObservedObject var model: ActiveWorkoutModel
  var timer: RestTimerModel
  var notifications: RestNotifications
  var keypad: GymKeypadState? = nil

  var body: some View {
    VStack(spacing: 0) {
      rest
      if let keypad, keypad.isVisible {
        GymNumericKeypad(keypad: keypad)
          .transition(.move(edge: .bottom).combined(with: .opacity))
      }
    }
    .fixedSize(horizontal: false, vertical: true)
    .animation(.snappy, value: timer.deadline != nil)
    .animation(.snappy, value: keypad?.isVisible == true)
  }

  @ViewBuilder
  private var rest: some View {
    if let deadline = timer.deadline {
      TimelineView(.animation(minimumInterval: 1.0 / 20.0, paused: false)) { context in
        RestTimerBar(
          deadline: deadline, totalSeconds: timer.rememberedDuration, now: context.date,
          notifications: notifications,
          compact: keypad?.isVisible == true,
          adjustRest: { await model.liveWorkout.controlRest(.adjustRest($0)) },
          skipRest: { await model.liveWorkout.controlRest(.skipRest) }
        )
        .frame(maxWidth: .infinity)
      }
      .transition(.move(edge: .bottom).combined(with: .opacity))
    }
  }
}
