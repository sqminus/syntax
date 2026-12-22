import Foundation

/// Remembers applied watch `commandId`s so a replayed transfer never logs twice.
final class WatchCommandIdempotencyStore {
  private let fileURL: URL
  private var sessions: [String: SessionRecord]

  init(fileURL: URL) {
    self.fileURL = fileURL
    sessions = Self.load(from: fileURL)
  }

  func contains(commandId: String, sessionId: String) -> Bool {
    sessions[sessionId]?.commandIds.contains(commandId) == true
  }

  func lastSequence(sessionId: String) -> Int? {
    sessions[sessionId]?.lastSequence
  }

  func record(commandId: String, sessionId: String, sequence: Int?) {
    var record = sessions[sessionId] ?? SessionRecord()
    record.commandIds.insert(commandId)
    if let sequence {
      record.lastSequence = max(record.lastSequence ?? sequence, sequence)
    }
    sessions[sessionId] = record
    persist()
  }

  func clear(sessionId: String) {
    sessions[sessionId] = nil
    persist()
  }

  private func persist() {
    let payload = DiskState(sessions: sessions)
    guard let data = try? WatchProtocolCodec.encode(payload) else { return }
    let directory = fileURL.deletingLastPathComponent()
    try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    try? data.write(to: fileURL, options: .atomic)
  }

  private static func load(from fileURL: URL) -> [String: SessionRecord] {
    guard let data = try? Data(contentsOf: fileURL),
      let state = try? WatchProtocolCodec.decode(DiskState.self, from: data)
    else { return [:] }
    return state.sessions
  }

  private struct SessionRecord: Codable, Equatable {
    var commandIds: Set<String> = []
    var lastSequence: Int?
  }

  private struct DiskState: Codable, Equatable {
    var sessions: [String: SessionRecord]
  }
}

extension WatchCommandIdempotencyStore {
  static func applicationSupport() -> WatchCommandIdempotencyStore {
    let root =
      FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
      ?? FileManager.default.temporaryDirectory
    return WatchCommandIdempotencyStore(
      fileURL: root.appending(path: "syntax-watch-commands.json"))
  }
}
