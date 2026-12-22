import ActivityKit
import SwiftUI
import WidgetKit

struct WorkoutLockScreen: View {
  let activity: WorkoutActivityPresentation

  var body: some View {
    Group {
      if #available(iOS 18.0, *) {
        WorkoutLockScreenFamily(activity: activity)
      } else {
        WorkoutLockScreenContent(activity: activity)
      }
    }
    .widgetURL(activity.url)
  }
}

@available(iOS 18.0, *)
private struct WorkoutLockScreenFamily: View {
  @Environment(\.activityFamily) private var family
  let activity: WorkoutActivityPresentation

  var body: some View {
    WorkoutLockScreenContent(activity: activity, small: family == .small)
  }
}

private struct WorkoutLockScreenContent: View {
  let activity: WorkoutActivityPresentation
  var small = false

  var body: some View {
    VStack(alignment: .leading, spacing: small ? 5 : 10) {
      ViewThatFits(in: .horizontal) {
        HStack(alignment: .center, spacing: 10) {
          WorkoutActivityLabel(activity: activity, small: small)
          Spacer(minLength: 4)
          readout
        }
        VStack(alignment: .leading, spacing: 4) {
          WorkoutActivityLabel(activity: activity, small: small)
          readout
        }
      }
      if !small {
        WorkoutActivityFooter(activity: activity)
      }
    }
    .padding(small ? 8 : 16)
  }

  private var readout: some View {
    WorkoutActivityReadout(activity: activity)
      .font(.system(small ? .title3 : .largeTitle, design: .rounded).weight(.semibold))
      .layoutPriority(1)
  }
}

struct WorkoutActivityLabel: View {
  @Environment(\.isLuminanceReduced) private var dimmed
  let activity: WorkoutActivityPresentation
  var small = false

  var body: some View {
    VStack(alignment: .leading, spacing: 2) {
      if !small {
        Text(activity.title)
          .font(.caption.weight(.semibold))
          .foregroundStyle(activity.tint.opacity(dimmed ? 0.75 : 1))
          .lineLimit(1)
      }
      Text(activity.state.exerciseName)
        .font(small ? .subheadline.weight(.semibold) : .headline)
        .lineLimit(1)
      if !detail.isEmpty {
        ViewThatFits(in: .horizontal) {
          Text(detail).fixedSize(horizontal: true, vertical: false)
          Text(
            activity.state.nextSetPreview.isEmpty
              ? activity.state.setProgress : activity.state.nextSetPreview)
        }
        .font(.caption.monospacedDigit())
        .lineLimit(1)
        .minimumScaleFactor(0.75)
      }
    }
    .foregroundStyle(WorkoutActivityPalette.ink)
    .accessibilityElement(children: .combine)
  }

  private var detail: String {
    let state = activity.state
    return [state.setProgress, state.nextSetPreview].filter { !$0.isEmpty }.joined(separator: " · ")
  }
}

struct WorkoutActivityReadout: View {
  let activity: WorkoutActivityPresentation
  var compact = false

  var body: some View {
    readout
      .monospacedDigit()
      .lineLimit(1)
      .minimumScaleFactor(0.75)
      .multilineTextAlignment(.trailing)
      .foregroundStyle(activity.tint)
  }

  @ViewBuilder private var readout: some View {
    switch activity.phase {
    case .lifting(let start):
      if compact, !activity.state.nextSetPreview.isEmpty {
        Text(activity.state.nextSetPreview)
      } else {
        elapsed(since: start)
      }
    case .resting(_, let end, _):
      if let interval = activity.progressInterval {
        Text(timerInterval: interval, countsDown: true)
          .accessibilityLabel("Rest remaining")
      } else {
        Text(end, style: .timer)
      }
    case .holding(let status, _):
      holdReadout(status)
    case .restDone:
      Text("GO").fontWeight(.heavy)
    }
  }

  @ViewBuilder private func holdReadout(_ status: RestActivityAttributes.HoldStatus) -> some View {
    switch status {
    case .getReady(let end):
      Text(timerInterval: (end - 3)...end, countsDown: true)
        .accessibilityLabel("Get ready")
    case .running(let start, _):
      elapsed(since: start)
    case .paused(let seconds):
      Text(Duration.seconds(seconds).formatted(.time(pattern: .minuteSecond)))
    }
  }

  private func elapsed(since start: Date) -> some View {
    Text(timerInterval: min(start, .distantFuture)...Date.distantFuture, countsDown: false)
  }
}

struct WorkoutActivityMark: View {
  let activity: WorkoutActivityPresentation

  var body: some View {
    Group {
      if let interval = activity.progressInterval {
        ProgressView(timerInterval: interval, countsDown: false)
          .labelsHidden()
          .progressViewStyle(.circular)
      } else if let fraction = activity.pausedProgress {
        ProgressView(value: fraction)
          .progressViewStyle(.circular)
      } else {
        Image(systemName: activity.symbol)
          .font(.caption.weight(.semibold))
      }
    }
    .frame(width: 18, height: 18)
    .tint(activity.tint)
    .foregroundStyle(activity.tint)
    .accessibilityLabel(activity.title)
  }
}

struct WorkoutActivityFooter: View {
  @Environment(\.isLuminanceReduced) private var dimmed
  let activity: WorkoutActivityPresentation

  var body: some View {
    VStack(spacing: 8) {
      progress
      if case .restDone = activity.phase {
        controls
          .opacity(dimmed ? 0 : 1)
          .allowsHitTesting(!dimmed)
          .accessibilityHidden(dimmed)
      } else if !dimmed {
        controls
      }
    }
  }

  @ViewBuilder private var progress: some View {
    if let interval = activity.progressInterval {
      WorkoutActivityInkBar(interval: interval, tint: activity.tint, dimmed: dimmed)
        .accessibilityLabel(activity.title)
    } else if let fraction = activity.pausedProgress {
      ProgressView(value: fraction)
        .tint(activity.tint.opacity(dimmed ? 0.45 : 1))
        .accessibilityLabel("Hold progress")
    }
  }

  @ViewBuilder private var controls: some View {
    HStack(spacing: 8) {
      switch activity.phase {
      case .resting:
        adjust("−15s", by: -15).accessibilityLabel("Subtract 15 seconds")
        adjust("+15s", by: 15).accessibilityLabel("Add 15 seconds")
        Button(intent: SkipRestLiveIntent(sessionID: activity.sessionID)) { pill("Skip") }
      case .holding(.running, _):
        holdControls("Pause")
      case .holding(.paused, _):
        holdControls("Resume")
      case .restDone:
        adjust("+30s", by: 30).accessibilityLabel("Rest 30 more seconds")
        if let url = activity.url {
          Link(destination: url) { pill("Open workout") }
        }
      case .lifting, .holding(.getReady, _):
        EmptyView()
      }
    }
    .buttonStyle(.plain)
  }

  private func adjust(_ title: String, by delta: Int) -> some View {
    Button(intent: AdjustRestLiveIntent(deltaSeconds: delta, sessionID: activity.sessionID)) {
      pill(title)
    }
  }

  @ViewBuilder private func holdControls(_ title: String) -> some View {
    Button(intent: ToggleSetHoldPauseIntent(sessionID: activity.sessionID)) { pill(title) }
    Button(intent: StopAndLogSetHoldIntent(sessionID: activity.sessionID)) { pill("Log") }
  }

  private func pill(_ title: String) -> some View {
    Text(title)
      .font(.subheadline.weight(.semibold).monospacedDigit())
      .lineLimit(1)
      .minimumScaleFactor(0.75)
      .foregroundStyle(WorkoutActivityPalette.ink)
      .frame(maxWidth: .infinity, minHeight: 36)
      .background(activity.tint.opacity(0.16), in: Capsule())
      .contentShape(Capsule())
  }
}

private struct WorkoutActivityInkBar: View {
  let interval: ClosedRange<Date>
  let tint: Color
  var dimmed = false

  var body: some View {
    ProgressView(timerInterval: interval, countsDown: false)
      .labelsHidden()
      .progressViewStyle(.linear)
      .tint(tint.opacity(dimmed ? 0.4 : 0.72))
      .background(WorkoutActivityPalette.ink.opacity(0.12), in: Capsule())
  }
}
