import Foundation

struct WatchAddSet: Equatable, Sendable {
  var exerciseIndex: Int?
  var exerciseId: String?
  var weight: Double?
  var weightUnit: WatchWeightUnit
  var reps: Int?
  var completedAt: Int?
  var kind: WatchExerciseKind? = nil
  var duration: String? = nil
  var durationSeconds: Int? = nil
  var distance: String? = nil
  var distanceValue: Double? = nil
  var distanceUnit: WatchDistanceUnit? = nil

  var resolvedKind: WatchExerciseKind {
    if let kind { return kind }
    if distance != nil || distanceValue != nil { return .distance }
    if duration != nil || durationSeconds != nil { return .timed }
    if weightUnit == .bw { return .bodyweight }
    return .load
  }
}

struct WatchFinishSummary: Equatable, Sendable {
  var watchWorkoutId: String?
  var startedAt: Int?
  var endedAt: Int?
  var averageHeartRate: Int?
  var activeCalories: Int?
}

extension WatchFinishSummary: Codable {
  enum CodingKeys: String, CodingKey {
    case watchWorkoutId, startedAt, endedAt, averageHeartRate, activeCalories
  }

  init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    watchWorkoutId = try container.decodeIfPresent(String.self, forKey: .watchWorkoutId)
    startedAt = try container.decodeIfPresent(Int.self, forKey: .startedAt)
    endedAt = try container.decodeIfPresent(Int.self, forKey: .endedAt)
    averageHeartRate = try container.decodeIfPresent(Int.self, forKey: .averageHeartRate)
    activeCalories = try container.decodeIfPresent(Int.self, forKey: .activeCalories)
  }

  func encode(to encoder: Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encodeIfPresent(watchWorkoutId, forKey: .watchWorkoutId)
    try container.encodeIfPresent(startedAt, forKey: .startedAt)
    try container.encodeIfPresent(endedAt, forKey: .endedAt)
    try container.encodeIfPresent(averageHeartRate, forKey: .averageHeartRate)
    try container.encodeIfPresent(activeCalories, forKey: .activeCalories)
  }
}

enum WatchWorkoutAction: Equatable, Sendable {
  case addSet(WatchAddSet)
  case adjustRest(deltaSeconds: Int)
  case skipRest
  case finishWorkout(WatchFinishSummary?)
}

struct WatchWorkoutCommand: Equatable, Sendable {
  var schemaVersion: Int
  var commandId: String
  var sessionId: String
  var clientTimestamp: Int
  var sequence: Int?
  var source: WatchCommandSource
  var action: WatchWorkoutAction
}

struct WatchCommandBatch: Equatable, Sendable {
  var schemaVersion: Int
  var sessionId: String
  var commands: [WatchWorkoutCommand]
}

extension WatchAddSet: Codable {
  enum CodingKeys: String, CodingKey {
    case exerciseIndex, exerciseId, weight, weightUnit, reps, completedAt
    case kind, duration, durationSeconds, distance, distanceValue, distanceUnit
  }
}

extension WatchWorkoutAction: Codable {
  private enum CodingKeys: String, CodingKey {
    case type, exerciseIndex, exerciseId, weight, weightUnit, reps, completedAt
    case kind, duration, durationSeconds, distance, distanceValue, distanceUnit
    case deltaSeconds, summary
  }

  private enum Kind: String, Codable {
    case addSet, adjustRest, skipRest, finishWorkout
  }

  init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    switch try container.decode(Kind.self, forKey: .type) {
    case .addSet:
      self = .addSet(try Self.decodeAddSet(container))
    case .adjustRest:
      self = .adjustRest(deltaSeconds: try container.decode(Int.self, forKey: .deltaSeconds))
    case .skipRest:
      self = .skipRest
    case .finishWorkout:
      self = .finishWorkout(
        try container.decodeIfPresent(WatchFinishSummary.self, forKey: .summary))
    }
  }

  func encode(to encoder: Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    switch self {
    case .addSet(let set):
      try container.encode(Kind.addSet, forKey: .type)
      try container.encodeIfPresent(set.exerciseIndex, forKey: .exerciseIndex)
      try container.encodeIfPresent(set.exerciseId, forKey: .exerciseId)
      try container.encodeIfPresent(set.weight, forKey: .weight)
      try container.encode(set.weightUnit, forKey: .weightUnit)
      try container.encodeIfPresent(set.reps, forKey: .reps)
      try container.encodeIfPresent(set.completedAt, forKey: .completedAt)
      try container.encodeIfPresent(set.kind, forKey: .kind)
      try container.encodeIfPresent(set.duration, forKey: .duration)
      try container.encodeIfPresent(set.durationSeconds, forKey: .durationSeconds)
      try container.encodeIfPresent(set.distance, forKey: .distance)
      try container.encodeIfPresent(set.distanceValue, forKey: .distanceValue)
      try container.encodeIfPresent(set.distanceUnit, forKey: .distanceUnit)
    case .adjustRest(let deltaSeconds):
      try container.encode(Kind.adjustRest, forKey: .type)
      try container.encode(deltaSeconds, forKey: .deltaSeconds)
    case .skipRest:
      try container.encode(Kind.skipRest, forKey: .type)
    case .finishWorkout(let summary):
      try container.encode(Kind.finishWorkout, forKey: .type)
      try container.encodeIfPresent(summary, forKey: .summary)
    }
  }

  private static func decodeAddSet(
    _ container: KeyedDecodingContainer<CodingKeys>
  ) throws -> WatchAddSet {
    WatchAddSet(
      exerciseIndex: try container.decodeIfPresent(Int.self, forKey: .exerciseIndex),
      exerciseId: try container.decodeIfPresent(String.self, forKey: .exerciseId),
      weight: try container.decodeIfPresent(Double.self, forKey: .weight),
      weightUnit: try container.decode(WatchWeightUnit.self, forKey: .weightUnit),
      reps: try container.decodeIfPresent(Int.self, forKey: .reps),
      completedAt: try container.decodeIfPresent(Int.self, forKey: .completedAt),
      kind: try container.decodeIfPresent(WatchExerciseKind.self, forKey: .kind),
      duration: try container.decodeIfPresent(String.self, forKey: .duration),
      durationSeconds: try container.decodeIfPresent(Int.self, forKey: .durationSeconds),
      distance: try container.decodeIfPresent(String.self, forKey: .distance),
      distanceValue: try container.decodeIfPresent(Double.self, forKey: .distanceValue),
      distanceUnit: try container.decodeIfPresent(WatchDistanceUnit.self, forKey: .distanceUnit))
  }
}

extension WatchWorkoutCommand: Codable {
  enum CodingKeys: String, CodingKey {
    case schemaVersion, commandId, sessionId, clientTimestamp, sequence, source, action
  }

  init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    schemaVersion = try container.decode(Int.self, forKey: .schemaVersion)
    commandId = try container.decode(String.self, forKey: .commandId)
    sessionId = try container.decode(String.self, forKey: .sessionId)
    clientTimestamp = try container.decode(Int.self, forKey: .clientTimestamp)
    sequence = try container.decodeIfPresent(Int.self, forKey: .sequence)
    source = try container.decode(WatchCommandSource.self, forKey: .source)
    action = try container.decode(WatchWorkoutAction.self, forKey: .action)
  }

  func encode(to encoder: Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encode(schemaVersion, forKey: .schemaVersion)
    try container.encode(commandId, forKey: .commandId)
    try container.encode(sessionId, forKey: .sessionId)
    try container.encode(clientTimestamp, forKey: .clientTimestamp)
    try container.encodeIfPresent(sequence, forKey: .sequence)
    try container.encode(source, forKey: .source)
    try container.encode(action, forKey: .action)
  }
}

extension WatchCommandBatch: Codable {
  enum CodingKeys: String, CodingKey {
    case schemaVersion, sessionId, commands
  }
}
