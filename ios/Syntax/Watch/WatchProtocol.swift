import Foundation

enum WatchProtocol {
  static let schemaVersion = 1
  static let maxSnapshotBytes = 4_096
  static let restNudgeSeconds = 15
  static let restExtendSeconds = 30
}

enum WatchCommandSource: String, Codable, Equatable, Sendable {
  case appleWatch
  case garmin
}

enum WatchWeightUnit: String, Codable, Equatable, Sendable {
  case kg
  case lbs
  case bw
}

enum WatchExerciseKind: String, Codable, Equatable, Sendable {
  case load
  case bodyweight
  case timed
  case distance
}

enum WatchDistanceUnit: String, Codable, Equatable, Sendable {
  case m
  case km
  case mi
}

enum WatchCommandStatus: String, Codable, Equatable, Sendable {
  case applied
  case duplicateSkipped
  case rejected
}

enum WatchRejectReason: String, Codable, Equatable, Sendable {
  case unknownSchema
  case sessionMismatch
  case noActiveSession
  case staleSequence
  case unknownExercise
  case invalidSet
  case noActiveRest
  case invalidRestDelta
  case cannotFinish
  case notSaved
  case malformed
}

enum WatchDurationText {
  static func format(seconds: Int) -> String {
    let clamped = max(0, seconds)
    if clamped < 60 { return "\(clamped)s" }
    let hours = clamped / 3600
    let minutes = (clamped % 3600) / 60
    let secs = clamped % 60
    if hours > 0 {
      return "\(hours):" + String(format: "%02d:%02d", minutes, secs)
    }
    return String(format: "%d:%02d", minutes, secs)
  }

  static func seconds(from text: String) -> Int? {
    var value = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !value.isEmpty, !value.contains(where: \.isWhitespace) else { return nil }
    if value.contains("."), !value.contains(":") {
      value = value.replacingOccurrences(of: ".", with: ":")
    }
    let multiplier = value.hasSuffix("m") && !value.contains(":") ? 60 : 1
    if value.hasSuffix("s") || (value.hasSuffix("m") && !value.contains(":")) {
      value.removeLast()
    }
    var seconds = 0
    for part in value.split(separator: ":", omittingEmptySubsequences: false) {
      guard let component = Int(part) else { return nil }
      let (scaled, overflow) = seconds.multipliedReportingOverflow(by: 60)
      let (sum, sumOverflow) = scaled.addingReportingOverflow(component)
      guard !overflow, !sumOverflow else { return nil }
      seconds = sum
    }
    let (total, overflow) = seconds.multipliedReportingOverflow(by: multiplier)
    return overflow ? nil : total
  }

  static func display(seconds: Int) -> String {
    let clamped = max(0, seconds)
    let hours = clamped / 3600
    let minutes = (clamped % 3600) / 60
    let secs = clamped % 60
    if hours > 0 {
      return "\(hours):" + String(format: "%02d:%02d", minutes, secs)
    }
    return String(format: "%d:%02d", minutes, secs)
  }
}

enum WatchDistanceText {
  static func format(_ value: Double, unit: WatchDistanceUnit) -> String {
    "\(display(value))\(unit.rawValue)"
  }

  static func display(_ value: Double) -> String {
    if value.isFinite, abs(value) < Double(Int.max / 2), value == value.rounded() {
      return String(Int(value))
    }
    return String(value)
  }

  static func parse(_ text: String) -> (value: Double, unit: WatchDistanceUnit)? {
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard let unit = unit(from: trimmed) else { return nil }
    let number = trimmed.prefix(while: { $0.isNumber || $0 == "." })
    guard let value = Double(number), value.isFinite, value >= 0 else { return nil }
    return (value, unit)
  }

  static func unit(from text: String) -> WatchDistanceUnit? {
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    let suffix = String(trimmed.drop(while: { $0.isNumber || $0 == "." || $0 == " " }))
    switch suffix {
    case "km": return .km
    case "mi", "mile", "miles": return .mi
    case "m", "meter", "meters": return .m
    default: return nil
    }
  }
}

enum WatchProtocolCodec {
  static func encoder() -> JSONEncoder {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    return encoder
  }

  static func decoder() -> JSONDecoder { JSONDecoder() }

  static func encode<T: Encodable>(_ value: T) throws -> Data {
    try encoder().encode(value)
  }

  static func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
    try decoder().decode(type, from: data)
  }

  static func epochSeconds(_ date: Date) -> Int {
    Int(date.timeIntervalSince1970.rounded(.down))
  }

  static func date(epochSeconds: Int) -> Date {
    Date(timeIntervalSince1970: TimeInterval(epochSeconds))
  }
}

/// WatchConnectivity and Connect IQ both feed JSON into this iPhone handler.
@MainActor
protocol WatchCommandHandling: AnyObject {
  func currentSnapshot() -> WatchWorkoutSnapshot?
  func handle(_ command: WatchWorkoutCommand) async -> WatchCommandAck
  func handle(_ batch: WatchCommandBatch) async -> WatchBatchResult
}
