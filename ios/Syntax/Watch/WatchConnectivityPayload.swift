import Foundation

enum WatchConnectivityKind: String, Codable, Equatable, Sendable {
  case command
  case batch
  case snapshot
  case ack
  case batchResult
  case idle
  case health
  case syncRequest
}

struct WatchHealthAnnouncement: Equatable, Sendable, Codable {
  var sessionId: String
  var watchWorkoutId: String
  var startedAt: Int?
}

enum WatchSessionClose: String, Codable, Equatable, Sendable {
  case finished
  case discarded
}

struct WatchIdleNotice: Equatable, Sendable, Codable {
  var sessionId: String?
  var close: WatchSessionClose?

  init(sessionId: String? = nil, close: WatchSessionClose? = nil) {
    self.sessionId = sessionId
    self.close = close
  }

  var healthStop: WatchHealthStop {
    close == .discarded ? .discard : .save
  }
}

/// Property-list dictionaries WatchConnectivity can send in both directions.
enum WatchConnectivityPayload {
  static let kindKey = "kind"
  static let bodyKey = "body"

  static func dictionary<T: Encodable>(
    kind: WatchConnectivityKind, value: T
  ) throws -> [String: Any] {
    [kindKey: kind.rawValue, bodyKey: try WatchProtocolCodec.encode(value)]
  }

  static func idleDictionary(
    close: WatchSessionClose? = nil, sessionId: String? = nil
  ) -> [String: Any] {
    guard close != nil || sessionId != nil else {
      return [kindKey: WatchConnectivityKind.idle.rawValue]
    }
    let notice = WatchIdleNotice(sessionId: sessionId, close: close)
    return (try? dictionary(kind: .idle, value: notice))
      ?? [kindKey: WatchConnectivityKind.idle.rawValue]
  }

  static func idleNotice(in dictionary: [String: Any]) -> WatchIdleNotice {
    (try? decode(WatchIdleNotice.self, from: dictionary)) ?? WatchIdleNotice()
  }

  static func syncRequestDictionary() -> [String: Any] {
    [kindKey: WatchConnectivityKind.syncRequest.rawValue]
  }

  static func kind(in dictionary: [String: Any]) -> WatchConnectivityKind? {
    (dictionary[kindKey] as? String).flatMap(WatchConnectivityKind.init(rawValue:))
  }

  static func body(in dictionary: [String: Any]) -> Data? {
    dictionary[bodyKey] as? Data
  }

  static func decode<T: Decodable>(_ type: T.Type, from dictionary: [String: Any]) throws -> T {
    guard let data = body(in: dictionary) else {
      throw CocoaError(.coderReadCorrupt)
    }
    return try WatchProtocolCodec.decode(type, from: data)
  }

  static func encodeFixture(_ data: Data, kind: WatchConnectivityKind) -> [String: Any] {
    [kindKey: kind.rawValue, bodyKey: data]
  }
}
