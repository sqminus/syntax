import Foundation

struct WatchCommandAck: Equatable, Sendable {
  var schemaVersion: Int
  var commandId: String
  var status: WatchCommandStatus
  var reason: WatchRejectReason?
  var snapshot: WatchWorkoutSnapshot?

  static func applied(commandId: String, snapshot: WatchWorkoutSnapshot?) -> Self {
    Self(
      schemaVersion: WatchProtocol.schemaVersion, commandId: commandId, status: .applied,
      reason: nil, snapshot: snapshot)
  }

  static func duplicate(commandId: String, snapshot: WatchWorkoutSnapshot?) -> Self {
    Self(
      schemaVersion: WatchProtocol.schemaVersion, commandId: commandId, status: .duplicateSkipped,
      reason: nil, snapshot: snapshot)
  }

  static func rejected(
    commandId: String, reason: WatchRejectReason, snapshot: WatchWorkoutSnapshot?
  ) -> Self {
    Self(
      schemaVersion: WatchProtocol.schemaVersion, commandId: commandId, status: .rejected,
      reason: reason, snapshot: snapshot)
  }
}

struct WatchBatchResult: Equatable, Sendable {
  var schemaVersion: Int
  var sessionId: String
  var results: [WatchCommandAck]
  var snapshot: WatchWorkoutSnapshot?
}

extension WatchCommandAck: Codable {
  enum CodingKeys: String, CodingKey {
    case schemaVersion, commandId, status, reason, snapshot
  }

  init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    schemaVersion = try container.decode(Int.self, forKey: .schemaVersion)
    commandId = try container.decode(String.self, forKey: .commandId)
    status = try container.decode(WatchCommandStatus.self, forKey: .status)
    reason = try container.decodeIfPresent(WatchRejectReason.self, forKey: .reason)
    snapshot = try container.decodeIfPresent(WatchWorkoutSnapshot.self, forKey: .snapshot)
  }

  func encode(to encoder: Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encode(schemaVersion, forKey: .schemaVersion)
    try container.encode(commandId, forKey: .commandId)
    try container.encode(status, forKey: .status)
    try container.encodeIfPresent(reason, forKey: .reason)
    try container.encodeIfPresent(snapshot, forKey: .snapshot)
  }
}

extension WatchBatchResult: Codable {
  enum CodingKeys: String, CodingKey {
    case schemaVersion, sessionId, results, snapshot
  }

  init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    schemaVersion = try container.decode(Int.self, forKey: .schemaVersion)
    sessionId = try container.decode(String.self, forKey: .sessionId)
    results = try container.decode([WatchCommandAck].self, forKey: .results)
    snapshot = try container.decodeIfPresent(WatchWorkoutSnapshot.self, forKey: .snapshot)
  }

  func encode(to encoder: Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encode(schemaVersion, forKey: .schemaVersion)
    try container.encode(sessionId, forKey: .sessionId)
    try container.encode(results, forKey: .results)
    try container.encodeIfPresent(snapshot, forKey: .snapshot)
  }
}
