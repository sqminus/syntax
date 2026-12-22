import Foundation
import WatchConnectivity

@MainActor
final class WatchConnectivityClient: NSObject, WCSessionDelegate, WatchSessionLinking {
  var onSnapshot: ((WatchWorkoutSnapshot?) -> Void)?
  var onIdle: ((WatchIdleNotice) -> Void)?
  var onQueueChange: (() -> Void)?

  private let queue: WatchOfflineQueue
  private var sessionId: String?
  private var endedSessionIds: Set<String> = []
  private var hasActiveSnapshot = false
  private var sendGate = WatchCommandSendGate()
  private var sendTimeout: Task<Void, Never>?
  private static let interactiveSendTimeout: Duration = .seconds(15)

  init(queue: WatchOfflineQueue = .applicationSupport()) {
    self.queue = queue
    super.init()
  }

  func activate() {
    guard WCSession.isSupported() else { return }
    let session = WCSession.default
    session.delegate = self
    session.activate()
  }

  func nextSequence(sessionId: String) -> Int {
    queue.nextSequence(sessionId: sessionId)
  }

  var hasUnsyncedCommands: Bool {
    guard let sessionId else { return false }
    return !queue.pending(sessionId: sessionId).isEmpty
  }

  func send(_ command: WatchWorkoutCommand) {
    queue.enqueue(command)
    sessionId = command.sessionId
    onQueueChange?()
    flush()
  }

  func announceHealth(_ announcement: WatchHealthAnnouncement) {
    guard let payload = try? WatchConnectivityPayload.dictionary(kind: .health, value: announcement)
    else { return }
    let session = WCSession.default
    try? session.updateApplicationContext(payload)
    session.transferUserInfo(payload)
    if session.isReachable {
      session.sendMessage(payload, replyHandler: nil, errorHandler: nil)
    }
  }

  nonisolated func session(
    _ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState,
    error: Error?
  ) {
    Task { @MainActor in
      self.applyContext(session.receivedApplicationContext)
      self.flush()
      self.requestSnapshotIfNeeded()
    }
  }

  nonisolated func session(
    _ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]
  ) {
    Task { @MainActor in self.applyContext(applicationContext) }
  }

  nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
    Task { @MainActor in self.handleIncoming(message) }
  }

  nonisolated func session(
    _ session: WCSession, didReceiveMessage message: [String: Any],
    replyHandler: @escaping ([String: Any]) -> Void
  ) {
    Task { @MainActor in
      self.handleIncoming(message)
      replyHandler([:])
    }
  }

  nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any]) {
    Task { @MainActor in self.handleIncoming(userInfo) }
  }

  nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
    Task { @MainActor in
      self.flush()
      self.requestSnapshotIfNeeded()
    }
  }

  private func requestSnapshotIfNeeded() {
    guard !hasActiveSnapshot else { return }
    let session = WCSession.default
    guard session.activationState == .activated, session.isReachable else { return }
    session.sendMessage(
      WatchConnectivityPayload.syncRequestDictionary(),
      replyHandler: { reply in
        Task { @MainActor in self.handleIncoming(reply) }
      },
      errorHandler: { _ in })
  }

  private func flush() {
    guard let sessionId, let batch = queue.batch(sessionId: sessionId) else { return }
    let session = WCSession.default
    guard session.activationState == .activated else { return }
    if sendGate.isBusy { return }
    if session.isReachable, batch.commands.count == 1, let command = batch.commands.first,
      let payload = try? WatchConnectivityPayload.dictionary(kind: .command, value: command)
    {
      sendInteractive(command, payload: payload, batch: batch)
      return
    }
    transfer(batch)
  }

  private func sendInteractive(
    _ command: WatchWorkoutCommand, payload: [String: Any], batch: WatchCommandBatch
  ) {
    guard sendGate.begin(command.commandId) else { return }
    armSendTimeout(command.commandId)
    WCSession.default.sendMessage(
      payload,
      replyHandler: { reply in
        Task { @MainActor in
          self.finishSend(command.commandId)
          self.handleIncoming(reply)
          self.flush()
        }
      },
      errorHandler: { _ in
        Task { @MainActor in
          self.finishSend(command.commandId)
          self.transfer(batch)
        }
      })
  }

  private func armSendTimeout(_ commandId: String) {
    sendTimeout?.cancel()
    sendTimeout = Task { @MainActor in
      try? await Task.sleep(for: Self.interactiveSendTimeout)
      guard !Task.isCancelled, self.sendGate.contains(commandId) else { return }
      self.finishSend(commandId)
      self.flush()
    }
  }

  private func finishSend(_ commandId: String) {
    sendTimeout?.cancel()
    sendTimeout = nil
    sendGate.end(commandId)
  }

  private func transfer(_ batch: WatchCommandBatch) {
    guard let payload = try? WatchConnectivityPayload.dictionary(kind: .batch, value: batch) else {
      return
    }
    WCSession.default.transferUserInfo(payload)
  }

  private func handleIncoming(_ dictionary: [String: Any]) {
    switch WatchConnectivityPayload.kind(in: dictionary) {
    case .ack:
      if let ack = try? WatchConnectivityPayload.decode(WatchCommandAck.self, from: dictionary),
        let sessionId
      {
        queue.acknowledge(ack, sessionId: sessionId)
        finishSend(ack.commandId)
        onQueueChange?()
        if ack.status != .rejected {
          deliver(ack.snapshot, idleClose: ack.snapshot == nil ? .finished : nil)
        } else if let snapshot = ack.snapshot {
          deliver(snapshot)
        }
        flush()
      }
    case .batchResult:
      if let result = try? WatchConnectivityPayload.decode(
        WatchBatchResult.self, from: dictionary)
      {
        queue.acknowledge(result)
        onQueueChange?()
        deliver(result.snapshot, idleClose: result.snapshot == nil ? .finished : nil)
        flush()
      }
    case .snapshot, .idle:
      applyContext(dictionary)
    default:
      break
    }
  }

  private func applyContext(_ dictionary: [String: Any]) {
    switch WatchConnectivityPayload.kind(in: dictionary) {
    case .snapshot:
      if let snapshot = try? WatchConnectivityPayload.decode(
        WatchWorkoutSnapshot.self, from: dictionary)
      {
        deliver(snapshot)
        flush()
      }
    case .idle:
      idle(WatchConnectivityPayload.idleNotice(in: dictionary))
    default:
      break
    }
  }

  private func deliver(_ snapshot: WatchWorkoutSnapshot?, idleClose: WatchSessionClose? = nil) {
    if let snapshot {
      guard !endedSessionIds.contains(snapshot.sessionId) else { return }
      sessionId = snapshot.sessionId
      hasActiveSnapshot = true
      onSnapshot?(snapshot)
      return
    }
    idle(WatchIdleNotice(sessionId: sessionId, close: idleClose))
  }

  private func idle(_ notice: WatchIdleNotice) {
    if let sessionId { endedSessionIds.insert(sessionId) }
    hasActiveSnapshot = false
    if let onIdle {
      onIdle(notice)
    } else {
      onSnapshot?(nil)
    }
  }
}
