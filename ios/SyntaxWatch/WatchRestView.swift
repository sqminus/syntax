import SwiftUI

struct WatchRestView: View {
  @ObservedObject var model: WatchSessionModel

  var body: some View {
    TimelineView(.periodic(from: .now, by: 0.2)) { context in
      restBody(now: context.date)
    }
  }

  private func restBody(now: Date) -> some View {
    let remaining = remainingSeconds(at: now)
    let progress = WatchDashboard.restRingProgress(
      remaining: remaining, total: max(model.restTotalSeconds, remaining))
    return GeometryReader { geo in
      let warning = remaining > 0 && remaining <= WatchDashboard.warningSeconds
      let chrome = WatchDashboard.restChrome(width: geo.size.width, height: geo.size.height)
      ZStack {
        bezelRing(progress: progress, warning: warning, chrome: chrome)
        VStack(spacing: 2) {
          Text(WatchDashboard.restClock(remaining))
            .font(
              .system(size: chrome.clockSize, weight: .semibold, design: .rounded).monospacedDigit()
            )
            .foregroundStyle(WatchInk.ink)
            .minimumScaleFactor(0.6)
            .lineLimit(1)
          if let preview = model.restPreview(remainingSeconds: remaining) {
            Text(preview)
              .font(.caption2.weight(.medium))
              .foregroundStyle(WatchInk.mute)
              .lineLimit(1)
              .minimumScaleFactor(0.7)
              .padding(.horizontal, chrome.controlsHorizontalInset)
          }
        }
        VStack(spacing: 0) {
          Spacer(minLength: 0)
          controls
            .padding(.horizontal, chrome.controlsHorizontalInset)
            .padding(.bottom, chrome.controlsBottomInset)
        }
      }
      .frame(width: geo.size.width, height: geo.size.height)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
  }

  private func bezelRing(progress: Double, warning: Bool, chrome: WatchRestChrome) -> some View {
    GeometryReader { geo in
      RoundedRectangle(cornerRadius: geo.size.width * 0.22, style: .continuous)
        .trim(from: 0, to: progress)
        .stroke(
          warning ? WatchInk.amber : WatchInk.ink,
          style: StrokeStyle(lineWidth: chrome.ringStroke, lineCap: .round)
        )
        .padding(chrome.ringPadding)
        .animation(.linear(duration: 0.2), value: progress)
        .accessibilityHidden(true)
    }
  }

  private var controls: some View {
    HStack(spacing: 8) {
      restButton("-15") { model.adjustRest(-15) }
      restButton("+15") { model.adjustRest(15) }
      Button {
        model.skipRest()
      } label: {
        Image(systemName: "forward.end.fill")
          .font(.caption.weight(.semibold))
          .foregroundStyle(WatchInk.ink)
          .frame(width: 32, height: 28)
          .background(WatchInk.capsule, in: Capsule())
      }
      .buttonStyle(.plain)
      .accessibilityLabel("Skip rest")
    }
  }

  private func restButton(_ title: String, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      Text(title)
        .font(.caption.weight(.semibold).monospacedDigit())
        .foregroundStyle(WatchInk.ink)
        .frame(minWidth: 36, minHeight: 28)
        .background(WatchInk.capsule, in: Capsule())
    }
    .buttonStyle(.plain)
  }

  private func remainingSeconds(at date: Date) -> Int {
    if let endsAt = model.snapshot?.restEndsAt {
      return max(0, endsAt - WatchProtocolCodec.epochSeconds(date))
    }
    return model.restRemainingSeconds
  }
}
