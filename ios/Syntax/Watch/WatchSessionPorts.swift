import Foundation

@MainActor
protocol WatchSessionLinking: AnyObject {
  var onSnapshot: ((WatchWorkoutSnapshot?) -> Void)? { get set }
  var onIdle: ((WatchIdleNotice) -> Void)? { get set }
  var onQueueChange: (() -> Void)? { get set }
  var hasUnsyncedCommands: Bool { get }
  func activate()
  func nextSequence(sessionId: String) -> Int
  func send(_ command: WatchWorkoutCommand)
  func announceHealth(_ announcement: WatchHealthAnnouncement)
}

@MainActor
protocol WatchHealthTracking: AnyObject {
  var onMetrics: ((Int?, Int?) -> Void)? { get set }
  var onStarted: ((WatchHealthAnnouncement) -> Void)? { get set }
  var finishSummary: WatchFinishSummary? { get }
  func startIfNeeded(sessionId: String)
  func finish()
  func discard()
}

@MainActor
protocol WatchHapticPlaying: AnyObject {
  func play(_ haptic: WatchRestHaptic)
}
