import SwiftUI

/// The minimized workout: status dot, title and a live clock; the whole bar resumes.
struct ActiveWorkoutMiniBar: View {
  @ObservedObject var model: ActiveWorkoutModel
  let resume: () -> Void

  @Environment(\.scenePhase) private var scenePhase
  @PaletteScheme private var colorScheme

  private var timer: SetTimerModel { model.setTimer.timer }

  var body: some View {
    Button(action: resume) {
      HStack(spacing: DesignTokens.Spacing.sm) {
        Circle()
          .fill(DesignTokens.color(.green, scheme: colorScheme))
          .frame(width: 8, height: 8)
          .accessibilityHidden(true)
        Text(timer.set?.exerciseName ?? title)
          .font(DesignTokens.font(.label))
          .foregroundStyle(DesignTokens.color(.ink1, scheme: colorScheme))
          .lineLimit(1)
        clock
        Spacer(minLength: DesignTokens.Spacing.sm)
        Image(systemName: "chevron.up")
          .font(.footnote.weight(.semibold))
          .foregroundStyle(.secondary)
          .accessibilityHidden(true)
      }
      .padding(.horizontal, DesignTokens.Spacing.lg)
      .frame(maxWidth: .infinity, minHeight: 44)
      .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
    .buttonStyle(.plain)
    .accessibilityElement(children: .combine)
    .accessibilityHint("Resumes the workout")
    .onAppear { tickSetTimer() }
    .onChange(of: scenePhase) { _, phase in
      if phase == .active { tickSetTimer() }
    }
    .accessibilityIdentifier("active-minibar")
  }

  @ViewBuilder
  private var clock: some View {
    if model.session?.startedAt != nil || model.session?.restDeadline != nil
      || activeRunningSetTimer
    {
      TimelineView(.periodic(from: .now, by: 1)) { context in
        clockLabel(at: context.date)
          .onChange(of: context.date) { _, _ in tickSetTimer() }
      }
    } else {
      clockLabel(at: .now)
    }
  }

  private var activeRunningSetTimer: Bool {
    switch timer.phase {
    case .getReady, .running: true
    case .idle, .paused: false
    }
  }

  private func clockLabel(at date: Date) -> some View {
    Text(Self.clockText(session: model.session, now: date, setTimer: timer))
      .font(DesignTokens.font(.label).weight(.regular).monospacedDigit())
      .foregroundStyle(DesignTokens.color(.ink2, scheme: colorScheme))
      .lineLimit(1)
      .fixedSize(horizontal: true, vertical: false)
      .layoutPriority(1)
      .accessibilityIdentifier(
        timer.set == nil ? "active-minibar-clock" : "active-minibar-set-timer")
  }

  private func tickSetTimer() {
    if activeRunningSetTimer { timer.tick(inForeground: scenePhase == .active) }
  }

  private var title: String {
    let heading = model.document?.heading
    if let title = heading?.title, !title.isEmpty { return title }
    if let date = heading?.date, !date.isEmpty { return date }
    return ActiveCopy.screenTitle
  }

  static func clockText(
    session: WorkoutSession?, now: Date, setTimer: SetTimerModel? = nil
  ) -> String {
    if let badge = setTimer?.badgeTime(at: now) { return badge }
    if let deadline = session?.restDeadline, !WorkoutClock.restEnded(deadline: deadline, now: now) {
      let left = WorkoutClock.remainingRestSeconds(deadline: deadline, now: now)
      return "Rest \(left / 60):\(String(format: "%02d", left % 60))"
    }
    guard let startedAt = session?.startedAt else { return "0:00" }
    return SessionClock.compact(since: startedAt, now: now)
  }
}

/// Shows the mini-bar above the tab bar while a workout runs behind the cover.
/// iOS 26.1 hosts it as the tab bar accessory; earlier systems inset each tab.
struct ActiveMiniBarHost: ViewModifier {
  enum Placement { case tabView, tabContent }

  let placement: Placement
  @ObservedObject var model: ActiveWorkoutModel
  var finishModel: WorkoutFinishModel
  var presentation: ActiveWorkoutPresentation
  let resume: () -> Void

  @PaletteScheme private var colorScheme

  private var showsBar: Bool {
    (model.relativePath != nil || (model.isStaged && !model.canCloseEmptyWorkout))
      && finishModel.summary == nil && !presentation.isPresented
  }

  func body(content: Content) -> some View {
    if #available(iOS 26.1, *) {
      if placement == .tabView {
        content.tabViewBottomAccessory(isEnabled: showsBar) {
          ActiveWorkoutMiniBar(model: model, resume: resume)
        }
      } else {
        content
      }
    } else if placement == .tabContent {
      content.safeAreaInset(edge: .bottom, spacing: 0) {
        if showsBar { floatingBar }
      }
    } else {
      content
    }
  }

  private var floatingBar: some View {
    let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
    return ActiveWorkoutMiniBar(model: model, resume: resume)
      .background(
        shape
          .fill(DesignTokens.color(.surface1, scheme: colorScheme))
          .shadow(color: .black.opacity(0.12), radius: 10, y: 2)
      )
      .overlay(shape.strokeBorder(DesignTokens.color(.line, scheme: colorScheme), lineWidth: 0.5))
      .padding(.horizontal, DesignTokens.Spacing.md)
      .padding(.bottom, DesignTokens.Spacing.sm)
  }
}
