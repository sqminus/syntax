import ActivityKit
import SwiftUI
import WidgetKit

@main
enum SyntaxLiveActivityBundle {
  static func main() {
    if #available(iOS 18.0, *) {
      SupplementalWorkoutWidget.main()
    } else {
      RestLiveActivityWidget.main()
    }
  }
}

@available(iOS 18.0, *)
private struct SupplementalWorkoutWidget: Widget {
  var body: some WidgetConfiguration {
    RestLiveActivityWidget().body.supplementalActivityFamilies([.small])
  }
}

struct RestLiveActivityWidget: Widget {
  var body: some WidgetConfiguration {
    ActivityConfiguration(for: RestActivityAttributes.self) { context in
      WorkoutLockScreen(activity: WorkoutActivityPresentation(context))
        .activityBackgroundTint(WorkoutActivityPalette.surface)
        .activitySystemActionForegroundColor(WorkoutActivityPalette.ink)
    } dynamicIsland: { context in
      let activity = WorkoutActivityPresentation(context)
      return DynamicIsland {
        DynamicIslandExpandedRegion(.leading) {
          WorkoutActivityLabel(activity: activity)
        }
        DynamicIslandExpandedRegion(.trailing) {
          WorkoutActivityReadout(activity: activity)
            .font(.title2.weight(.semibold))
        }
        DynamicIslandExpandedRegion(.bottom) {
          WorkoutActivityFooter(activity: activity)
        }
      } compactLeading: {
        WorkoutActivityMark(activity: activity)
      } compactTrailing: {
        WorkoutActivityReadout(activity: activity, compact: true)
          .font(.caption.weight(.semibold))
          .frame(maxWidth: 72)
      } minimal: {
        WorkoutActivityMark(activity: activity)
      }
      .widgetURL(activity.url)
      .keylineTint(activity.tint)
    }
  }
}

// WHY: ActivityKit executes LiveActivityIntent in the app process.
enum LiveWorkoutBridge {
  @MainActor static func perform(_ action: LiveWorkoutAction, sessionID: UUID) async {}
}

enum WorkoutActivityPalette {
  static let surface = rgb(0x0D, 0x0D, 0x0C)
  static let ink = rgb(0xF5, 0xF5, 0xF3)
  static let cyan = rgb(0x32, 0xAD, 0xE6)
  static let green = rgb(0x30, 0xD1, 0x58)

  private static func rgb(_ red: Double, _ green: Double, _ blue: Double) -> Color {
    Color(red: red / 255, green: green / 255, blue: blue / 255)
  }
}

struct WorkoutActivityPresentation {
  let state: RestActivityAttributes.ContentState
  let phase: RestActivityAttributes.Phase
  let sessionID: UUID
  let isStale: Bool

  init(_ context: ActivityViewContext<RestActivityAttributes>) {
    state = context.state
    phase = context.state.displayedPhase(isStale: context.isStale)
    sessionID = context.attributes.sessionID
    isStale = context.isStale
  }

  var url: URL? { RestActivityAttributes.workoutURL(sessionID: sessionID) }

  var tint: Color {
    switch phase {
    case .lifting: WorkoutActivityPalette.ink
    case .resting: WorkoutActivityPalette.ink
    case .holding: targetHit ? WorkoutActivityPalette.green : WorkoutActivityPalette.cyan
    case .restDone: WorkoutActivityPalette.green
    }
  }

  var title: String {
    switch phase {
    case .lifting: "Workout"
    case .resting: "Rest"
    case .holding(.getReady, _): "Get ready"
    case .holding(.paused, _): targetHit ? "Target hit · Paused" : "Paused"
    case .holding(.running, _): targetHit ? "Target hit" : "Hold"
    case .restDone: "Rest complete"
    }
  }

  var targetHit: Bool {
    switch phase {
    case .holding(.running(_, let target), _):
      guard let target else { return false }
      if case .holding(.running, _) = state.phase { return isStale || target <= .now }
      return target <= .now
    case .holding(.paused(let elapsed), let target):
      return target.map { elapsed >= $0 } ?? false
    default:
      return false
    }
  }

  var progressInterval: ClosedRange<Date>? {
    switch phase {
    case .resting(let start, let end, _): min(start, end)...end
    case .holding(.running(let start, let target?), _): min(start, target)...target
    default: nil
    }
  }

  var pausedProgress: Double? {
    guard case .holding(.paused(let elapsed), let target?) = phase, target > 0 else {
      return nil
    }
    return min(1, Double(elapsed) / Double(target))
  }

  var symbol: String {
    switch phase {
    case .lifting: "dumbbell"
    case .resting: "timer"
    case .holding: "stopwatch"
    case .restDone: "bolt.fill"
    }
  }
}
