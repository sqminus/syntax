import Foundation
import WatchConnectivity

/// iPhone WatchConnectivity endpoint. Vault writes stay on `WatchCommandHandler`.
@MainActor
final class WatchConnectivityPhoneSession: NSObject, WCSessionDelegate {
  static let shared = WatchConnectivityPhoneSession()

  private var currentWorkout: () -> ActiveWorkoutModel? = { nil }
  private var finisher: WorkoutFinishModel?
  private var handler: WatchCommandHandler?
  private let inboundTurn = ReorderTurn()
  private var finishedSessionIds: Set<String> = []
  private var lastSnapshotSessionId: String?
  private(set) var lastPublishedPayload: [String: Any]?

  private static var isUnitTestHost: Bool {
    NSClassFromString("XCTestCase") != nil
  }

  func bind(
    currentWorkout: @escaping () -> ActiveWorkoutModel?, finisher: WorkoutFinishModel?
  ) {
    self.currentWorkout = currentWorkout
    self.finisher = finisher
    handler = WatchCommandHandler(currentWorkout: currentWorkout, finisher: finisher)
    lastSnapshotSessionId = nil
    publishCurrentSnapshot()
  }

  func activate() {
    guard !Self.isUnitTestHost, WCSession.isSupported() else { return }
    let session = WCSession.default
    session.delegate = self
    session.activate()
  }

  func publishCurrentSnapshot() {
    let payload = snapshotDictionary()
    rememberFinishedSession(in: payload)
    lastPublishedPayload = payload
    send(payload)
  }

  func reply(to dictionary: [String: Any]) async -> [String: Any] {
    await handle(dictionary)
  }

  nonisolated func session(
    _ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState,
    error: Error?
  ) {
    Task { @MainActor in
      if let error { self.logFailure("activate", session: session, error: error) }
      self.publishCurrentSnapshot()
    }
  }

  nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}

  nonisolated func sessionDidDeactivate(_ session: WCSession) {
    session.activate()
  }

  nonisolated func sessionWatchStateDidChange(_ session: WCSession) {
    Task { @MainActor in
      self.publishCurrentSnapshot()
    }
  }

  nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
    Task { @MainActor in
      self.publishCurrentSnapshot()
    }
  }

  nonisolated func session(
    _ session: WCSession, didReceiveMessage message: [String: Any],
    replyHandler: @escaping ([String: Any]) -> Void
  ) {
    Task { @MainActor in
      let reply = await self.handle(message)
      replyHandler(reply)
    }
  }

  nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
    Task { @MainActor in
      _ = await self.handle(message)
    }
  }

  nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any]) {
    Task { @MainActor in
      let reply = await self.handle(userInfo)
      guard !Self.isUnitTestHost, WCSession.isSupported(),
        WCSession.default.activationState == .activated
      else { return }
      WCSession.default.transferUserInfo(reply)
    }
  }

  nonisolated func session(
    _ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]
  ) {
    Task { @MainActor in
      if WatchConnectivityPayload.kind(in: applicationContext) == .health {
        WatchConnectivityIngress.recordHealth(applicationContext)
      }
    }
  }

  private func send(_ payload: [String: Any]) {
    guard !Self.isUnitTestHost, WCSession.isSupported() else { return }
    let session = WCSession.default
    guard session.activationState == .activated else { return }
    do {
      try session.updateApplicationContext(payload)
    } catch {
      logFailure("updateApplicationContext", session: session, error: error)
    }
    if session.isReachable {
      session.sendMessage(
        payload, replyHandler: nil,
        errorHandler: { error in
          Task { @MainActor in
            self.logFailure("sendMessage", session: WCSession.default, error: error)
          }
        })
    }
  }

  private func logFailure(_ operation: StaticString, session: WCSession, error: Error) {
    let error = error as NSError
    SyntaxLog.watchConnectivity.error(
      """
      \(operation, privacy: .public) failed \
      paired=\(session.isPaired, privacy: .public) \
      installed=\(session.isWatchAppInstalled, privacy: .public) \
      reachable=\(session.isReachable, privacy: .public) \
      \(error.domain, privacy: .public) \(error.code, privacy: .public) \
      \(error.localizedDescription, privacy: .public)
      """)
  }

  private func handle(_ dictionary: [String: Any]) async -> [String: Any] {
    await inboundTurn.acquire()
    let reply = await deliver(dictionary)
    await inboundTurn.release()
    return reply
  }

  private func deliver(_ dictionary: [String: Any]) async -> [String: Any] {
    switch WatchConnectivityPayload.kind(in: dictionary) {
    case .health:
      WatchConnectivityIngress.recordHealth(dictionary)
      return WatchConnectivityPayload.idleDictionary()
    case .syncRequest:
      let payload = snapshotDictionary()
      publishCurrentSnapshot()
      return payload
    default:
      break
    }
    guard let handler else {
      return WatchConnectivityPayload.idleDictionary()
    }
    let reply = await WatchConnectivityIngress.reply(to: dictionary, handler: handler)
    publishCurrentSnapshot()
    return reply
  }

  private func snapshotDictionary() -> [String: Any] {
    if finisher?.summary != nil {
      return idlePayload(close: .finished)
    }
    if let snapshot = handler?.currentSnapshot()
      ?? currentWorkout().flatMap({
        WatchSnapshotBuilder.snapshot(from: $0)
      }), !finishedSessionIds.contains(snapshot.sessionId)
    {
      lastSnapshotSessionId = snapshot.sessionId
      return
        (try? WatchConnectivityPayload.dictionary(kind: .snapshot, value: snapshot))
        ?? idlePayload(close: nil)
    }
    let close: WatchSessionClose? = lastSnapshotSessionId == nil ? nil : .discarded
    return idlePayload(close: close)
  }

  private func idlePayload(close: WatchSessionClose?) -> [String: Any] {
    let sessionId = lastSnapshotSessionId
    if close == .discarded, let sessionId {
      WatchHealthOwnership.shared.clear(sessionId: sessionId)
    }
    if close != nil { lastSnapshotSessionId = nil }
    return WatchConnectivityPayload.idleDictionary(close: close, sessionId: sessionId)
  }

  private func rememberFinishedSession(in payload: [String: Any]) {
    guard WatchConnectivityPayload.kind(in: payload) != .snapshot else { return }
    if finisher?.summary != nil, let sessionId = currentWorkout()?.session?.activityID.uuidString {
      finishedSessionIds.insert(sessionId)
    }
    if let previous = lastPublishedPayload,
      WatchConnectivityPayload.kind(in: previous) == .snapshot,
      let snapshot = try? WatchConnectivityPayload.decode(WatchWorkoutSnapshot.self, from: previous)
    {
      finishedSessionIds.insert(snapshot.sessionId)
    }
  }
}
