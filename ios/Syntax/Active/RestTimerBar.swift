import SwiftUI

enum RestClock {
  static func label(_ seconds: Int) -> String {
    let value = max(0, seconds)
    return String(format: "%d:%02d", value / 60, value % 60)
  }
}

/// Rest countdown pinned above the home indicator while a rest is running.
struct RestTimerBar: View {
  let deadline: Date
  let totalSeconds: Int
  let now: Date
  var notifications: RestNotifications? = nil
  var compact = false
  var adjustRest: (Int) async -> Void
  var skipRest: () async -> Void

  @PaletteScheme private var colorScheme
  @State private var adjustTaps = 0
  @State private var skipTaps = 0

  var body: some View {
    Group {
      if compact {
        ticker
      } else {
        expandedBar
      }
    }
    .background {
      ZStack {
        Rectangle().fill(.bar)
        RestInkFill(progress: Double(fraction), scheme: colorScheme, wash: 0.1)
      }
    }
    .sensoryFeedback(.impact(weight: .light), trigger: adjustTaps)
    .sensoryFeedback(.impact(weight: .medium), trigger: skipTaps)
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier("rest-timer")
  }

  private var ticker: some View {
    HStack(spacing: DesignTokens.Spacing.xs) {
      Text("\(String(localized: "REST")) \(RestClock.label(remaining))")
        .font(DesignTokens.font(.label).monospacedDigit())
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .foregroundStyle(DesignTokens.color(.ink1, scheme: colorScheme))
        .contentTransition(.numericText(countsDown: true))
        .animation(.snappy(duration: 0.2), value: remaining)
        .accessibilityLabel("Rest remaining")
        .accessibilityValue(RestClock.label(remaining))
        .accessibilityIdentifier("active-rest")
      Spacer(minLength: 0)
      controls
    }
    .padding(.horizontal, DesignTokens.Spacing.sm)
    .frame(height: 44)
    .overlay(alignment: .top) { RestProgress(fraction: fraction, height: 2) }
    .modifier(SnapshotAppearMarker(screen: .activeRestKeypad))
  }

  private var expandedBar: some View {
    VStack(spacing: DesignTokens.Spacing.sm) {
      ViewThatFits(in: .horizontal) {
        HStack(spacing: DesignTokens.Spacing.md) {
          countdown
          Spacer(minLength: DesignTokens.Spacing.sm)
          HStack(spacing: DesignTokens.Spacing.sm) {
            alertButton
            controls
          }
        }
        VStack(alignment: .trailing, spacing: DesignTokens.Spacing.sm) {
          HStack {
            countdown
            Spacer(minLength: 0)
            alertButton
          }
          controls
        }
      }
      RestProgress(fraction: fraction)
    }
    .padding(.horizontal, DesignTokens.Spacing.lg)
    .padding(.vertical, DesignTokens.Spacing.md)
    .overlay(alignment: .top) {
      Rectangle()
        .fill(DesignTokens.color(.line, scheme: colorScheme))
        .frame(height: 0.5)
    }
  }

  @ViewBuilder
  private var alertButton: some View {
    if let notifications, notifications.canOfferPermission {
      TimerAlertButton(notifications: notifications, label: String(localized: "Enable rest alerts"))
        .accessibilityIdentifier("rest-enable-alerts")
    }
  }

  private var remaining: Int { WorkoutClock.remainingRestSeconds(deadline: deadline, now: now) }

  private var fraction: CGFloat {
    CGFloat(RestInterval(endsAt: deadline, totalSeconds: totalSeconds).fillProgress(at: now))
  }

  private var countdown: some View {
    VStack(alignment: .leading, spacing: 0) {
      Text("REST")
        .font(DesignTokens.font(.columnHeader))
        .tracking(DesignTokens.labelTracking)
        .foregroundStyle(DesignTokens.color(.ink2, scheme: colorScheme))
      Text(RestClock.label(remaining))
        .font(.title2.weight(.semibold).monospacedDigit())
        .foregroundStyle(DesignTokens.color(.ink1, scheme: colorScheme))
        .contentTransition(.numericText(countsDown: true))
        .animation(.snappy(duration: 0.2), value: remaining)
        .accessibilityLabel("Rest remaining")
        .accessibilityValue(RestClock.label(remaining))
        .accessibilityIdentifier("active-rest")
    }
  }

  private var controls: some View {
    HStack(spacing: compact ? DesignTokens.Spacing.xs : DesignTokens.Spacing.sm) {
      adjust("−15s", by: -15, label: String(localized: "Decrease rest by 15 seconds"))
      adjust("+15s", by: 15, label: String(localized: "Increase rest by 15 seconds"))
      skipButton
    }
  }

  private func adjust(_ title: String, by seconds: Int, label: String) -> some View {
    Button {
      adjustTaps += 1
      Task { await adjustRest(seconds) }
    } label: {
      controlLabel(title, accent: false)
    }
    .buttonStyle(.syntaxPressable)
    .accessibilityLabel(label)
  }

  private var skipButton: some View {
    Button {
      skipTaps += 1
      Task { await skipRest() }
    } label: {
      controlLabel(String(localized: "Skip"), accent: true)
    }
    .buttonStyle(.syntaxPressable)
    .accessibilityLabel("Skip rest")
    .accessibilityIdentifier("rest-skip")
  }

  private func controlLabel(_ title: String, accent: Bool) -> some View {
    Text(title)
      .font(DesignTokens.font(compact ? .caption : .label).weight(.semibold).monospacedDigit())
      .lineLimit(1)
      .fixedSize()
      .foregroundStyle(DesignTokens.color(accent ? .onAccent : .ink1, scheme: colorScheme))
      .padding(.horizontal, compact ? DesignTokens.Spacing.sm : DesignTokens.Spacing.md)
      .frame(minWidth: 44, minHeight: compact ? 30 : 44)
      .background(
        RoundedRectangle(cornerRadius: compact ? 8 : 12, style: .continuous)
          .fill(DesignTokens.color(accent ? .accent : .surface2, scheme: colorScheme))
      )
      .frame(minHeight: 44)
      .contentShape(Rectangle())
  }
}

struct TimerAlertButton: View {
  let notifications: RestNotifications
  let label: String

  @PaletteScheme private var colorScheme

  var body: some View {
    Button {
      notifications.offerPermission()
    } label: {
      Image(systemName: "bell.slash")
        .font(.body.weight(.medium))
        .foregroundStyle(DesignTokens.color(.ink2, scheme: colorScheme))
        .frame(width: 44, height: 44)
        .contentShape(Rectangle())
    }
    .buttonStyle(.syntaxPressable)
    .accessibilityLabel(label)
  }
}

private struct RestProgress: View {
  let fraction: CGFloat
  var height: CGFloat = 4
  @PaletteScheme private var colorScheme

  var body: some View {
    GeometryReader { proxy in
      ZStack(alignment: .leading) {
        Capsule().fill(DesignTokens.color(.surface3, scheme: colorScheme))
        Capsule()
          .fill(DesignTokens.color(.ink1, scheme: colorScheme).opacity(0.55))
          .frame(width: proxy.size.width * fraction)
      }
    }
    .frame(height: height)
    .animation(.linear(duration: 0.2), value: fraction)
    .accessibilityHidden(true)
  }
}
