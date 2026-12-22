import Foundation

/// Durable watch-side command queue. Replay keeps `commandId` so iPhone skips duplicates.
final class WatchOfflineQueue {
  private let fileURL: URL
  private var state: DiskState

  init(fileURL: URL) {
    self.fileURL = fileURL
    state = Self.load(from: fileURL)
  }

  func nextSequence(sessionId: String) -> Int {
    let next = (state.sessions[sessionId]?.lastSequence ?? 0) + 1
    var record = state.sessions[sessionId] ?? SessionRecord()
    record.lastSequence = next
    state.sessions[sessionId] = record
    persist()
    return next
  }

  func enqueue(_ command: WatchWorkoutCommand) {
    var record = state.sessions[command.sessionId] ?? SessionRecord()
    if record.pending.contains(where: { $0.commandId == command.commandId }) { return }
    record.pending.append(command)
    if let sequence = command.sequence {
      record.lastSequence = max(record.lastSequence ?? sequence, sequence)
    }
    state.sessions[command.sessionId] = record
    persist()
  }

  func pending(sessionId: String) -> [WatchWorkoutCommand] {
    ordered(state.sessions[sessionId]?.pending ?? [])
  }

  func batch(sessionId: String) -> WatchCommandBatch? {
    let commands = pending(sessionId: sessionId)
    guard !commands.isEmpty else { return nil }
    return WatchCommandBatch(
      schemaVersion: WatchProtocol.schemaVersion, sessionId: sessionId, commands: commands)
  }

  func acknowledge(_ ack: WatchCommandAck, sessionId: String) {
    guard var record = state.sessions[sessionId] else { return }
    if shouldDrop(ack) {
      record.pending.removeAll { $0.commandId == ack.commandId }
      state.sessions[sessionId] = record
      persist()
    }
  }

  func acknowledge(_ result: WatchBatchResult) {
    for ack in result.results {
      acknowledge(ack, sessionId: result.sessionId)
    }
  }

  func clear(sessionId: String) {
    state.sessions[sessionId] = nil
    persist()
  }

  private func shouldDrop(_ ack: WatchCommandAck) -> Bool {
    switch ack.status {
    case .applied, .duplicateSkipped:
      return true
    case .rejected:
      return ack.reason != .noActiveSession
    }
  }

  private func ordered(_ commands: [WatchWorkoutCommand]) -> [WatchWorkoutCommand] {
    guard commands.allSatisfy({ $0.sequence != nil }) else { return commands }
    return commands.sorted { ($0.sequence ?? 0) < ($1.sequence ?? 0) }
  }

  private func persist() {
    guard let data = try? WatchProtocolCodec.encode(state) else { return }
    let directory = fileURL.deletingLastPathComponent()
    try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    try? data.write(to: fileURL, options: .atomic)
  }

  private static func load(from fileURL: URL) -> DiskState {
    guard let data = try? Data(contentsOf: fileURL),
      let state = try? WatchProtocolCodec.decode(DiskState.self, from: data)
    else { return DiskState() }
    return state
  }

  private struct SessionRecord: Codable, Equatable {
    var pending: [WatchWorkoutCommand] = []
    var lastSequence: Int?
  }

  private struct DiskState: Codable, Equatable {
    var sessions: [String: SessionRecord] = [:]
  }
}

struct WatchCommandSendGate: Equatable {
  private(set) var inFlight: Set<String> = []

  var isBusy: Bool { !inFlight.isEmpty }

  mutating func begin(_ commandId: String) -> Bool {
    guard inFlight.isEmpty else { return false }
    inFlight.insert(commandId)
    return true
  }

  mutating func end(_ commandId: String) {
    inFlight.remove(commandId)
  }

  func contains(_ commandId: String) -> Bool {
    inFlight.contains(commandId)
  }
}

extension WatchOfflineQueue {
  static func applicationSupport() -> WatchOfflineQueue {
    let root =
      FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
      ?? FileManager.default.temporaryDirectory
    return WatchOfflineQueue(fileURL: root.appending(path: "syntax-watch-offline.json"))
  }
}
