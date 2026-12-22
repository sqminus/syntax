import SwiftUI

/// The navigation-bar title block: workout name over a live clock and save state.
struct WorkoutHeaderView: View {
  let title: String
  let startedAt: Date?
  let acknowledgement: EditAcknowledgement
  var rename: (() -> Void)?

  @PaletteScheme private var colorScheme
  @Environment(\.horizontalSizeClass) private var sizeClass

  /// The bar sizes a principal item to its text, so an uncapped title runs
  /// under the minimize, menu and Finish buttons.
  static func maxTitleWidth(_ sizeClass: UserInterfaceSizeClass?) -> CGFloat {
    sizeClass == .regular ? 360 : 150
  }

  static func elapsed(startedAt: Date, now: Date) -> String {
    SessionClock.elapsed(since: startedAt, now: now)
  }

  var body: some View {
    VStack(spacing: 0) {
      titleButton
      if startedAt == nil {
        clockLine(now: .now)
      } else {
        TimelineView(.periodic(from: .now, by: 1)) { context in
          clockLine(now: context.date)
        }
      }
    }
    .frame(maxWidth: Self.maxTitleWidth(sizeClass), alignment: .center)
  }

  private var titleButton: some View {
    Button {
      rename?()
    } label: {
      HStack(spacing: DesignTokens.Spacing.xs) {
        Text(title)
          .font(DesignTokens.font(.label))
          .foregroundStyle(DesignTokens.color(.ink1, scheme: colorScheme))
          .lineLimit(1)
          .truncationMode(.tail)
        if rename != nil {
          Image(systemName: "pencil")
            .font(.system(size: 10, weight: .medium))
            .foregroundStyle(DesignTokens.color(.ink3, scheme: colorScheme))
            .accessibilityHidden(true)
        }
      }
    }
    .buttonStyle(.plain)
    .disabled(rename == nil)
    .accessibilityHint(rename == nil ? "" : "Renames this workout")
    .accessibilityIdentifier("active-title")
    .accessibilityAddTraits(.isHeader)
  }

  private func clockLine(now: Date) -> some View {
    let elapsed = SessionClock.compact(since: startedAt ?? now, now: now)
    return HStack(spacing: DesignTokens.Spacing.xs) {
      Text(elapsed)
        .font(DesignTokens.font(.caption).monospacedDigit())
        .accessibilityLabel("Elapsed")
        .accessibilityValue(elapsed)
        .accessibilityIdentifier("active-elapsed")
      let status = Self.barStatus(acknowledgement)
      if !status.isEmpty {
        Text("· \(status)")
          .font(DesignTokens.font(.caption))
          .lineLimit(1)
          .accessibilityLabel(status)
          .accessibilityIdentifier("workout-save-status")
      }
    }
    .foregroundStyle(DesignTokens.color(.ink2, scheme: colorScheme))
  }

  /// The bar has room for a word; the full message shows above the cards.
  /// A normal save stays quiet so the bar reads as a clock.
  static func barStatus(_ acknowledgement: EditAcknowledgement) -> String {
    switch acknowledgement {
    case .idle, .saved: ""
    case .pending: String(localized: "Saving")
    case .conflict, .needsReview, .failed: String(localized: "Not saved")
    }
  }

  static func statusText(_ acknowledgement: EditAcknowledgement) -> String {
    switch acknowledgement {
    case .idle: ""
    case .pending: String(localized: "Saving")
    case .saved: String(localized: "Saved")
    case .conflict, .needsReview: String(localized: "This file changed elsewhere.")
    case .failed: String(localized: "Could not save. Your numbers are still here.")
    }
  }
}

/// Finish sits in the bar as the one prominent action; it never scrolls away.
struct WorkoutFinishButton: View {
  let enabled: Bool
  let finish: () -> Void

  var body: some View {
    Button(action: finish) {
      Text("Finish")
    }
    .buttonStyle(.syntaxToolbarFinish(enabled: enabled))
    .disabled(!enabled)
    .accessibilityLabel(ActiveCopy.finish)
    .accessibilityIdentifier("active-finish")
  }
}
