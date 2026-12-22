import Foundation

struct WatchExerciseSnapshot: Equatable, Sendable {
  var exerciseId: String
  var index: Int
  var name: String
  var weight: Double?
  var weightUnit: WatchWeightUnit
  var reps: Int?
  var completedSets: Int
  var targetSets: Int
  var restSeconds: Int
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

/// Compact live-session payload for WatchConnectivity and Connect IQ.
struct WatchWorkoutSnapshot: Equatable, Sendable {
  var schemaVersion: Int
  var sessionId: String
  var updatedAt: Int
  var currentExerciseIndex: Int
  var currentExercise: WatchExerciseSnapshot
  var orderedExercises: [WatchExerciseSnapshot]
  var restEndsAt: Int?
  var restRemainingSeconds: Int
  var prToken: String? = nil
  var nextSetPreview: String? = nil
}

extension WatchExerciseSnapshot: Codable {
  enum CodingKeys: String, CodingKey {
    case exerciseId, index, name, weight, weightUnit, reps, completedSets, targetSets, restSeconds
    case kind, duration, durationSeconds, distance, distanceValue, distanceUnit
  }

  init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    exerciseId = try container.decode(String.self, forKey: .exerciseId)
    index = try container.decode(Int.self, forKey: .index)
    name = try container.decode(String.self, forKey: .name)
    weight = try container.decodeIfPresent(Double.self, forKey: .weight)
    weightUnit = try container.decode(WatchWeightUnit.self, forKey: .weightUnit)
    reps = try container.decodeIfPresent(Int.self, forKey: .reps)
    completedSets = try container.decode(Int.self, forKey: .completedSets)
    targetSets = try container.decode(Int.self, forKey: .targetSets)
    restSeconds = try container.decode(Int.self, forKey: .restSeconds)
    kind = try container.decodeIfPresent(WatchExerciseKind.self, forKey: .kind)
    duration = try container.decodeIfPresent(String.self, forKey: .duration)
    durationSeconds = try container.decodeIfPresent(Int.self, forKey: .durationSeconds)
    distance = try container.decodeIfPresent(String.self, forKey: .distance)
    distanceValue = try container.decodeIfPresent(Double.self, forKey: .distanceValue)
    distanceUnit = try container.decodeIfPresent(WatchDistanceUnit.self, forKey: .distanceUnit)
    if distanceValue == nil, let distance, let parsed = WatchDistanceText.parse(distance) {
      distanceValue = parsed.value
      if distanceUnit == nil { distanceUnit = parsed.unit }
    }
    if durationSeconds == nil, let duration {
      durationSeconds = WatchDurationText.seconds(from: duration)
    }
  }

  func encode(to encoder: Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encode(exerciseId, forKey: .exerciseId)
    try container.encode(index, forKey: .index)
    try container.encode(name, forKey: .name)
    try container.encodeIfPresent(weight, forKey: .weight)
    try container.encode(weightUnit, forKey: .weightUnit)
    try container.encodeIfPresent(reps, forKey: .reps)
    try container.encode(completedSets, forKey: .completedSets)
    try container.encode(targetSets, forKey: .targetSets)
    try container.encode(restSeconds, forKey: .restSeconds)
    try container.encodeIfPresent(kind, forKey: .kind)
    try container.encodeIfPresent(duration, forKey: .duration)
    try container.encodeIfPresent(durationSeconds, forKey: .durationSeconds)
    try container.encodeIfPresent(distance, forKey: .distance)
    try container.encodeIfPresent(distanceValue, forKey: .distanceValue)
    try container.encodeIfPresent(distanceUnit, forKey: .distanceUnit)
  }
}

extension WatchWorkoutSnapshot: Codable {
  enum CodingKeys: String, CodingKey {
    case schemaVersion, sessionId, updatedAt, currentExerciseIndex, currentExercise
    case orderedExercises, restEndsAt, restRemainingSeconds, prToken, nextSetPreview
  }

  init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    schemaVersion = try container.decode(Int.self, forKey: .schemaVersion)
    sessionId = try container.decode(String.self, forKey: .sessionId)
    updatedAt = try container.decode(Int.self, forKey: .updatedAt)
    currentExerciseIndex = try container.decode(Int.self, forKey: .currentExerciseIndex)
    currentExercise = try container.decode(WatchExerciseSnapshot.self, forKey: .currentExercise)
    orderedExercises = try container.decode([WatchExerciseSnapshot].self, forKey: .orderedExercises)
    restEndsAt = try container.decodeIfPresent(Int.self, forKey: .restEndsAt)
    restRemainingSeconds = try container.decode(Int.self, forKey: .restRemainingSeconds)
    prToken = try container.decodeIfPresent(String.self, forKey: .prToken)
    nextSetPreview = try container.decodeIfPresent(String.self, forKey: .nextSetPreview)
  }

  func encode(to encoder: Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encode(schemaVersion, forKey: .schemaVersion)
    try container.encode(sessionId, forKey: .sessionId)
    try container.encode(updatedAt, forKey: .updatedAt)
    try container.encode(currentExerciseIndex, forKey: .currentExerciseIndex)
    try container.encode(currentExercise, forKey: .currentExercise)
    try container.encode(orderedExercises, forKey: .orderedExercises)
    try container.encodeIfPresent(restEndsAt, forKey: .restEndsAt)
    try container.encode(restRemainingSeconds, forKey: .restRemainingSeconds)
    try container.encodeIfPresent(prToken, forKey: .prToken)
    try container.encodeIfPresent(nextSetPreview, forKey: .nextSetPreview)
  }
}
