import Foundation

/// Pushes snapshots to Garmin and applies inbound `WatchCommandBatch` JSON on iPhone.
@MainActor
final class GarminWatchBridge {
  private let handler: WatchCommandHandling
  private let transport: GarminWatchTransport

  init(handler: WatchCommandHandling, transport: GarminWatchTransport) {
    self.handler = handler
    self.transport = transport
  }

  func start() {
    transport.setReceiver { [weak self] payload in
      Task { @MainActor in
        await self?.reply(to: payload)
      }
    }
  }

  func stop() {
    transport.setReceiver(nil)
  }

  func pushCurrentSnapshot() async {
    guard let snapshot = handler.currentSnapshot() else { return }
    guard let data = try? WatchProtocolCodec.encode(snapshot) else { return }
    try? await transport.send(data)
  }

  /// Decodes a Garmin payload, applies it, and returns the matching ack JSON.
  func ingest(_ payload: Data) async -> Data {
    let json = GarminWatchPayload.jsonData(from: payload) ?? payload
    if let batch = try? WatchProtocolCodec.decode(WatchCommandBatch.self, from: json) {
      let result = await handler.handle(batch)
      return (try? WatchProtocolCodec.encode(result)) ?? Data()
    }
    if let command = try? WatchProtocolCodec.decode(WatchWorkoutCommand.self, from: json) {
      let ack = await handler.handle(command)
      return (try? WatchProtocolCodec.encode(ack)) ?? Data()
    }
    return malformedAck()
  }

  private func reply(to payload: Data) async {
    let ack = await ingest(payload)
    try? await transport.send(ack)
    await pushCurrentSnapshot()
  }

  private func malformedAck() -> Data {
    let ack = WatchCommandAck.rejected(
      commandId: "", reason: .malformed, snapshot: handler.currentSnapshot())
    return (try? WatchProtocolCodec.encode(ack)) ?? Data()
  }
}
