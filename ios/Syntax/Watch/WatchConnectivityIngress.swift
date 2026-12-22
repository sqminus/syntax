import Foundation

/// Decodes a WatchConnectivity dictionary and returns the matching reply dictionary.
@MainActor
enum WatchConnectivityIngress {
  static func reply(
    to dictionary: [String: Any], handler: WatchCommandHandling
  ) async -> [String: Any] {
    if WatchConnectivityPayload.kind(in: dictionary) == .health {
      recordHealth(dictionary)
      return WatchConnectivityPayload.idleDictionary()
    }
    if let data = WatchConnectivityPayload.body(in: dictionary) {
      return await reply(toJSON: data, handler: handler)
    }
    return await reply(toJSON: Data(), handler: handler)
  }

  static func reply(toJSON data: Data, handler: any WatchCommandHandling) async -> [String: Any] {
    if let batch = try? WatchProtocolCodec.decode(WatchCommandBatch.self, from: data),
      looksLikeBatch(data)
    {
      recordHealth(from: batch)
      let result = await handler.handle(batch)
      return
        (try? WatchConnectivityPayload.dictionary(kind: .batchResult, value: result))
        ?? WatchConnectivityPayload.idleDictionary()
    }
    if let command = try? WatchProtocolCodec.decode(WatchWorkoutCommand.self, from: data) {
      recordHealth(from: command)
      let ack = await handler.handle(command)
      return
        (try? WatchConnectivityPayload.dictionary(kind: .ack, value: ack))
        ?? WatchConnectivityPayload.idleDictionary()
    }
    let ack = WatchCommandAck.rejected(
      commandId: "", reason: .malformed, snapshot: handler.currentSnapshot())
    return
      (try? WatchConnectivityPayload.dictionary(kind: .ack, value: ack))
      ?? WatchConnectivityPayload.idleDictionary()
  }

  static func recordHealth(_ dictionary: [String: Any]) {
    guard
      let announcement = try? WatchConnectivityPayload.decode(
        WatchHealthAnnouncement.self, from: dictionary)
    else { return }
    WatchHealthOwnership.shared.record(
      sessionId: announcement.sessionId, watchWorkoutId: announcement.watchWorkoutId)
  }

  private static func recordHealth(from command: WatchWorkoutCommand) {
    guard case .finishWorkout(let summary) = command.action,
      let watchWorkoutId = summary?.watchWorkoutId
    else { return }
    WatchHealthOwnership.shared.record(sessionId: command.sessionId, watchWorkoutId: watchWorkoutId)
  }

  private static func recordHealth(from batch: WatchCommandBatch) {
    for command in batch.commands { recordHealth(from: command) }
  }

  private static func looksLikeBatch(_ data: Data) -> Bool {
    guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
      return false
    }
    return object["commands"] != nil
  }
}
