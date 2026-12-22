import Foundation

extension WatchSessionModel {
  func startRestTicker() {
    restTimer?.invalidate()
    restTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
      Task { @MainActor in self?.tickRest() }
    }
  }

  func refreshRest() {
    guard let snapshot else { return }
    let remaining = remainingSeconds(from: snapshot)
    let previous = restRemainingSeconds
    let continuing = previous > 0 && remaining > 0
    if remaining > 0 {
      restTotalSeconds = WatchDashboard.restTotalSeconds(
        remaining: remaining, planned: current?.restSeconds ?? remaining,
        previousTotal: continuing ? restTotalSeconds : 0)
      warningArmed = WatchDashboard.warningArmed(
        remaining: remaining, continuing: continuing, previouslyArmed: warningArmed)
      if previous == 0 { restSkipped = false }
    }
    restRemainingSeconds = remaining
    if let cue = WatchDashboard.restCue(
      previousRemaining: previous, remaining: remaining, warningArmed: warningArmed,
      skipped: restSkipped)
    {
      playRestCue(cue, sessionId: snapshot.sessionId, restEndsAt: snapshot.restEndsAt)
      if cue == .warning { warningArmed = false }
    }
    if remaining == 0 {
      restTotalSeconds = 0
      warningArmed = false
      restSkipped = false
    }
  }

  private func remainingSeconds(from snapshot: WatchWorkoutSnapshot) -> Int {
    if let endsAt = snapshot.restEndsAt {
      return max(0, endsAt - WatchProtocolCodec.epochSeconds(now()))
    }
    return snapshot.restRemainingSeconds
  }

  private func playRestCue(_ cue: WatchRestHaptic, sessionId: String, restEndsAt: Int?) {
    if cue == .completed, lastHapticSession == sessionId, lastHapticRestEnd == restEndsAt {
      return
    }
    if cue == .completed {
      lastHapticSession = sessionId
      lastHapticRestEnd = restEndsAt
    }
    haptics.play(cue)
  }
}
