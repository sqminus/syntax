import SwiftUI

struct WatchWorkoutView: View {
  @ObservedObject var model: WatchSessionModel
  @State private var page = WatchWorkoutPage.dashboard

  var body: some View {
    ZStack(alignment: .top) {
      screen
      if model.snapshot != nil {
        HStack {
          Spacer(minLength: 0)
          WatchHeartRateCorner(heartRate: model.heartRate)
        }
        .padding(.top, 1)
        .padding(.trailing, 2)
      }
      if model.showsUnsyncedDot {
        Circle()
          .fill(WatchInk.amber)
          .frame(width: 5, height: 5)
          .padding(.top, 2)
          .accessibilityHidden(true)
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(WatchInk.canvas)
    .watchPRFlash(model.prFlashing)
    .onChange(of: model.snapshot?.sessionId) { _, _ in
      page = .dashboard
    }
  }

  @ViewBuilder
  private var screen: some View {
    if WatchDashboard.showsFinishPage(hasActiveWorkout: model.snapshot != nil) {
      workoutPages
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .simultaneousGesture(finishSwipe)
    } else {
      WatchIdleView()
    }
  }

  @ViewBuilder
  private var workoutPages: some View {
    switch page {
    case .dashboard:
      dashboard
    case .finish:
      WatchFinishView(model: model)
    }
  }

  @ViewBuilder
  private var dashboard: some View {
    if model.restRemainingSeconds > 0 {
      WatchRestView(model: model)
    } else {
      WatchActiveSetView(model: model)
    }
  }

  private var finishSwipe: some Gesture {
    DragGesture(minimumDistance: WatchDashboard.finishSwipeDistance).onEnded { value in
      page = WatchDashboard.pageAfterSwipe(
        current: page, translationX: value.translation.width,
        hasActiveWorkout: model.snapshot != nil)
    }
  }
}

extension View {
  @ViewBuilder
  func watchPRFlash(_ active: Bool) -> some View {
    if active {
      colorInvert()
    } else {
      self
    }
  }
}

enum WatchInk {
  static let canvas = Color.black
  static let ink = Color.white
  static let dim = Color.white.opacity(0.28)
  static let mute = Color.white.opacity(0.55)
  static let amber = Color(red: 1, green: 0.72, blue: 0.18)
  static let capsule = Color.white.opacity(0.16)
}
