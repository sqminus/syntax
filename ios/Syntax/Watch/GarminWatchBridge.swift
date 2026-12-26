import Foundation
import os

/// Pushes snapshots to Garmin and applies inbound `WatchCommandBatch` JSON on iPhone.
@MainActor
final class GarminWatchBridge {
  private static let logger = Logger(
    subsystem: Bundle.main.bundleIdentifier ?? "com.yuanjiasu.syntax",
    category: "GarminWatchBridge"
  )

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
    let data: Data
    do {
      data = try WatchProtocolCodec.encode(snapshot)
    } catch {
      Self.logger.error("Failed to encode Garmin snapshot: \(error.localizedDescription, privacy: .public)")
      return
    }
    do {
      try await transport.send(data)
    } catch {
      Self.logger.error("Failed to send Garmin snapshot: \(error.localizedDescription, privacy: .public)")
    }
  }

  /// Decodes a Garmin payload, applies it, and returns the matching ack JSON.
  func ingest(_ payload: Data) async -> Data {
    let json = GarminWatchPayload.jsonData(from: payload) ?? payload
    let batchError: Error
    do {
      let batch = try WatchProtocolCodec.decode(WatchCommandBatch.self, from: json)
      let result = await handler.handle(batch)
      return encodeOrEmpty(result, context: "batch result")
    } catch {
      batchError = error
    }
    do {
      let command = try WatchProtocolCodec.decode(WatchWorkoutCommand.self, from: json)
      let ack = await handler.handle(command)
      return encodeOrEmpty(ack, context: "command ack")
    } catch {
      Self.logger.error(
        "Failed to decode Garmin payload (batch: \(batchError.localizedDescription, privacy: .public); command: \(error.localizedDescription, privacy: .public))"
      )
      return malformedAck()
    }
  }

  private func reply(to payload: Data) async {
    let ack = await ingest(payload)
    do {
      try await transport.send(ack)
    } catch {
      Self.logger.error("Failed to send Garmin ack: \(error.localizedDescription, privacy: .public)")
    }
    await pushCurrentSnapshot()
  }

  private func malformedAck() -> Data {
    let ack = WatchCommandAck.rejected(
      commandId: "", reason: .malformed, snapshot: handler.currentSnapshot())
    return encodeOrEmpty(ack, context: "malformed ack")
  }

  private func encodeOrEmpty<T: Encodable>(_ value: T, context: String) -> Data {
    do {
      return try WatchProtocolCodec.encode(value)
    } catch {
      Self.logger.error(
        "Failed to encode Garmin \(context, privacy: .public): \(error.localizedDescription, privacy: .public)"
      )
      return Data()
    }
  }
}
