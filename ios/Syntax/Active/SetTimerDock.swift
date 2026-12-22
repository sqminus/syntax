import SwiftUI

struct SetTimerDock: View {
  let timer: SetTimerModel
  var notifications: RestNotifications? = nil
  let cancel: () -> Void
  let finish: (Bool) -> Void

  @Environment(\.scenePhase) private var scenePhase
  @PaletteScheme private var colorScheme

  var body: some View {
    Group {
      if let schedule {
        TimelineView(schedule) { context in
          panel(at: context.date)
            .onChange(of: context.date) { _, _ in tick() }
        }
      } else {
        panel(at: .now)
      }
    }
    .fixedSize(horizontal: false, vertical: true)
    .onChange(of: scenePhase) { _, phase in
      if phase == .active { tick() }
    }
    .onAppear { tick() }
  }

  private var schedule: PeriodicTimelineSchedule? {
    switch timer.phase {
    case .idle, .paused:
      nil
    case .getReady(let endsAt, _):
      .periodic(from: endsAt - Double(SetTimerModel.preparationSeconds), by: 0.1)
    case .running(let run):
      .periodic(from: run.startedAt + run.accumulatedPause, by: 1)
    }
  }

  @ViewBuilder
  private func panel(at date: Date) -> some View {
    if let set = timer.set {
      VStack(spacing: DesignTokens.Spacing.sm) {
        header(set, at: date)
        if case .getReady = timer.phase {
          Text("Get ready")
            .font(DesignTokens.font(.label))
            .foregroundStyle(DesignTokens.color(.ink2, scheme: colorScheme))
        }
        clock(at: date)
        if let target = set.targetSeconds {
          let elapsed = timer.elapsed(at: date)
          targetProgress(target, elapsed: elapsed)
        }
        actions(at: date)
      }
      .frame(maxWidth: 460)
      .frame(maxWidth: .infinity)
      .padding(DesignTokens.Spacing.md)
      .background(.bar)
      .overlay(alignment: .top) {
        Rectangle().fill(DesignTokens.color(.line, scheme: colorScheme)).frame(height: 1)
      }
      .accessibilityElement(children: .contain)
      .accessibilityIdentifier("set-timer-dock")
      .modifier(SnapshotAppearMarker(screen: .activeSetTimer, ready: targetHit))
    }
  }

  private var targetHit: Bool {
    guard case .running(let run) = timer.phase else { return false }
    return run.targetNotified
  }

  private func header(_ set: SetTimerModel.TimedSet, at date: Date) -> some View {
    HStack {
      Text("\(set.exerciseName) · Set \(set.setIndex + 1)")
        .font(DesignTokens.font(.label))
        .lineLimit(1)
      Spacer(minLength: DesignTokens.Spacing.xs)
      if let notifications, notifications.canOfferPermission,
        let target = set.targetSeconds, timer.elapsed(at: date) < target
      {
        TimerAlertButton(notifications: notifications, label: "Enable timer alerts")
          .accessibilityIdentifier("set-timer-enable-alerts")
      }
      Button(action: cancel) {
        Image(systemName: "xmark")
          .font(.body.weight(.semibold))
          .frame(width: 44, height: 44)
          .contentShape(Rectangle())
      }
      .buttonStyle(.syntaxPressable)
      .accessibilityLabel("Cancel timer")
      .accessibilityIdentifier("set-timer-cancel")
    }
    .foregroundStyle(DesignTokens.color(.ink1, scheme: colorScheme))
  }

  private func clock(at date: Date) -> some View {
    let label: String
    switch timer.phase {
    case .getReady(let endsAt, _):
      let remaining = timer.countdown(endingAt: endsAt, at: date)
      label = remaining > 0 ? "\(remaining)" : "GO"
    case .running(let run) where run.accumulatedPause == 0 && run.elapsed(at: date) < 0.8:
      label = "GO"
    default:
      label = GymTimeFormatter.formatSeconds(timer.elapsed(at: date))
    }
    return Text(label)
      .font(.largeTitle.weight(.bold).monospacedDigit())
      .lineLimit(1)
      .minimumScaleFactor(0.5)
      .foregroundStyle(DesignTokens.color(.ink1, scheme: colorScheme))
      .contentTransition(.numericText())
      .animation(.snappy(duration: 0.2), value: label)
      .accessibilityIdentifier("set-timer-clock")
  }

  private func targetProgress(_ target: Int, elapsed: Int) -> some View {
    let hit = elapsed >= target
    let tone = DesignTokens.color(hit ? .green : .accent, scheme: colorScheme)
    let time = GymTimeFormatter.formatSeconds(hit ? elapsed - target : target)
    return VStack(spacing: DesignTokens.Spacing.xs) {
      Text(hit ? "+\(time)" : "Goal \(time)")
        .font(DesignTokens.font(.label).monospacedDigit())
        .foregroundStyle(DesignTokens.color(hit ? .green : .ink2, scheme: colorScheme))
        .lineLimit(1)
        .minimumScaleFactor(0.6)
      ProgressView(value: Double(min(elapsed, target)), total: Double(target))
        .tint(tone)
        .accessibilityHidden(true)
    }
  }

  @ViewBuilder
  private func actions(at date: Date) -> some View {
    switch timer.phase {
    case .idle:
      EmptyView()
    case .getReady:
      action("Skip", primary: true, id: "set-timer-skip") { timer.skipCountdown() }
    case .running:
      HStack(spacing: DesignTokens.Spacing.sm) {
        action("Pause", id: "set-timer-pause") { timer.pause() }
        action("Log", primary: true, id: "set-timer-stop") { finish(true) }
      }
    case .paused:
      let time = GymTimeFormatter.formatSeconds(timer.elapsed(at: date))
      HStack(spacing: DesignTokens.Spacing.sm) {
        action("Fill \(time)", id: "set-timer-fill") { finish(false) }
        action("Resume", primary: true, id: "set-timer-resume") { timer.resume() }
      }
    }
  }

  private func action(
    _ title: String, primary: Bool = false, id: String, perform: @escaping () -> Void
  ) -> some View {
    Button(action: perform) {
      Text(title)
        .font(DesignTokens.font(.label))
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .foregroundStyle(DesignTokens.color(primary ? .onGreen : .ink1, scheme: colorScheme))
        .frame(maxWidth: .infinity, minHeight: 52)
        .background(
          DesignTokens.color(primary ? .green : .surface2, scheme: colorScheme),
          in: RoundedRectangle(cornerRadius: 10, style: .continuous)
        )
    }
    .buttonStyle(.syntaxPressable)
    .accessibilityIdentifier(id)
  }

  private func tick() {
    timer.tick(inForeground: scenePhase == .active)
  }
}
