import Foundation
import HealthKit

enum HealthWorkoutActivity: Hashable {
  case strength
  case running
  case rowing
  case cycling
  case core
  case hybrid

  var activityType: HKWorkoutActivityType {
    switch self {
    case .strength: .traditionalStrengthTraining
    case .running: .running
    case .rowing: .rowing
    case .cycling: .cycling
    case .core: .coreTraining
    case .hybrid: .crossTraining
    }
  }

  static func classify(_ exercises: [ExerciseRecord]) -> HealthWorkoutActivity? {
    let activities = Set(
      exercises.flatMap { exercise in
        let name = nameTokens(exercise.name)
        return exercise.sets.map { activity(for: $0.body, name: name) }
      })
    guard let first = activities.first else { return nil }
    return activities.count == 1 ? first : .hybrid
  }

  static func nameTokens(_ name: String) -> Set<String> {
    Set(name.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init))
  }

  static func activity(for body: SetBodyView, name: Set<String>) -> HealthWorkoutActivity {
    if !name.isDisjoint(with: ["hyrox", "sled", "prowler"]) { return .hybrid }
    switch body {
    case .load, .labeled:
      return .strength
    case .cardio(_, _, .some):
      return .hybrid
    case .cardio, .distance, .timed:
      if let aerobic = aerobicActivity(named: name) { return aerobic }
      if case .timed = body { return .core }
      return .hybrid
    }
  }

  static func aerobicActivity(named name: Set<String>) -> HealthWorkoutActivity? {
    if !name.isDisjoint(with: ["cycling", "cycle", "bike", "bikeerg", "biking", "bicycling"]) {
      return .cycling
    }
    if !name.isDisjoint(with: ["rowing", "rowerg", "concept2"])
      || (name.contains("row") && name.contains("erg"))
    {
      return .rowing
    }
    if !name.isDisjoint(with: ["run", "running", "treadmill", "jog", "jogging"]) {
      return .running
    }
    return nil
  }
}

struct HealthWorkoutRecord: Equatable, Sendable {
  let activityType: HKWorkoutActivityType
  let start: Date
  let end: Date
  var distances: [HealthWorkoutDistance: Double] = [:]

  var duration: TimeInterval { end.timeIntervalSince(start) }
}

enum HealthWorkoutDistance: CaseIterable, Sendable {
  case walkingRunning, cycling, rowing

  var quantityType: HKQuantityType? {
    switch self {
    case .walkingRunning: return HKQuantityType(.distanceWalkingRunning)
    case .cycling: return HKQuantityType(.distanceCycling)
    case .rowing:
      if #available(iOS 18.0, *) { return HKQuantityType(.distanceRowing) }
      return nil
    }
  }

  static func totals(in exercises: [ExerciseRecord]) -> [Self: Double] {
    var totals: [Self: Double] = [:]
    for exercise in exercises {
      let name = HealthWorkoutActivity.nameTokens(exercise.name)
      for set in exercise.sets {
        guard let distance = LoggedDistance(set.body),
          let type = distanceType(for: set.body, name: name, exercise: exercise.name)
        else { continue }
        totals[type, default: 0] += distance.meters
      }
    }
    return totals.filter { $0.value.isFinite }
  }

  private static func distanceType(
    for body: SetBodyView, name: Set<String>, exercise: String
  ) -> Self? {
    switch HealthWorkoutActivity.aerobicActivity(named: name) {
    case .running?: return .walkingRunning
    case .cycling?: return .cycling
    case .rowing?: return .rowing
    default: break
    }
    if !name.isDisjoint(with: ["swim", "swimming", "ski", "skierg", "skating", "elliptical"]) {
      return nil
    }
    if case .distance = body { return .walkingRunning }
    if !name.isDisjoint(with: ["walk", "walking", "hiking", "sled", "prowler"])
      || ExerciseDistanceConfig.isLoadedDistance(named: exercise)
    {
      return .walkingRunning
    }
    return nil
  }
}

enum HealthAuthorizationOutcome: Equatable, Sendable {
  case authorized
  case denied
  case unavailable
  case failed(String)

  init(status: HKAuthorizationStatus) {
    self = status == .sharingAuthorized ? .authorized : .denied
  }
}

protocol HealthWorkoutStoring: Sendable {
  var isAvailable: Bool { get }
  /// Nil until the user has answered the Health permission sheet.
  func currentAuthorization() -> HealthAuthorizationOutcome?
  func requestAuthorization() async -> HealthAuthorizationOutcome
  func save(_ record: HealthWorkoutRecord) async throws
}

struct SystemHealthWorkoutStore: HealthWorkoutStoring {
  private let store = HKHealthStore()

  var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

  func currentAuthorization() -> HealthAuthorizationOutcome? {
    guard isAvailable else { return .unavailable }
    let status = store.authorizationStatus(for: HKObjectType.workoutType())
    return status == .notDetermined ? nil : HealthAuthorizationOutcome(status: status)
  }

  func requestAuthorization() async -> HealthAuthorizationOutcome {
    guard isAvailable else { return .unavailable }
    let workout = HKObjectType.workoutType()
    do {
      let distances = HealthWorkoutDistance.allCases.compactMap(\.quantityType)
      try await store.requestAuthorization(toShare: Set([workout] + distances), read: [])
    } catch {
      SyntaxLog.failure(SyntaxLog.healthKit, "Health authorization", error)
      return .failed(error.localizedDescription)
    }
    return HealthAuthorizationOutcome(status: store.authorizationStatus(for: workout))
  }

  func save(_ record: HealthWorkoutRecord) async throws {
    let samples = await distanceSamples(for: record)
    let configuration = HKWorkoutConfiguration()
    configuration.activityType = record.activityType
    let builder = HKWorkoutBuilder(
      healthStore: store, configuration: configuration, device: .local())
    try await builder.beginCollection(at: record.start)
    if !samples.isEmpty { try await builder.addSamples(samples) }
    try await builder.endCollection(at: record.end)
    _ = try await builder.finishWorkout()
  }

  private func distanceSamples(for record: HealthWorkoutRecord) async -> [HKQuantitySample] {
    let distances = record.distances.compactMap { kind, meters in
      kind.quantityType.map { ($0, meters) }
    }
    if store.authorizationStatus(for: HKObjectType.workoutType()) == .sharingAuthorized {
      let newTypes = distances.map { $0.0 }.filter {
        store.authorizationStatus(for: $0) == .notDetermined
      }
      if !newTypes.isEmpty {
        try? await store.requestAuthorization(toShare: Set(newTypes), read: [])
      }
    }
    return distances.compactMap { type, meters in
      guard store.authorizationStatus(for: type) == .sharingAuthorized else { return nil }
      return HKQuantitySample(
        type: type, quantity: HKQuantity(unit: .meter(), doubleValue: meters),
        start: record.start, end: record.end)
    }
  }

}

/// Copies a finished workout to Apple Health after the vault file is saved.
/// Health is a secondary copy, so save failures never block the vault file.
@MainActor final class HealthKitWorkoutWriter {
  static let shared = HealthKitWorkoutWriter()

  private let store: any HealthWorkoutStoring
  private let isEnabled: () -> Bool

  init(
    store: any HealthWorkoutStoring = SystemHealthWorkoutStore(),
    isEnabled: @escaping () -> Bool = {
      UserDefaults.standard.bool(forKey: AppSettingsKey.healthKit)
    }
  ) {
    self.store = store
    self.isEnabled = isEnabled
  }

  func currentAuthorization() -> HealthAuthorizationOutcome? {
    guard store.isAvailable else { return .unavailable }
    return store.currentAuthorization()
  }

  func requestAuthorization() async -> HealthAuthorizationOutcome {
    guard store.isAvailable else { return .unavailable }
    return await store.requestAuthorization()
  }

  @discardableResult
  func saveCompleted(
    exercises: [ExerciseRecord], startedAt: Date?, endedAt: Date = Date(),
    watchWorkoutId: String? = nil
  ) -> Task<Bool, Never>? {
    guard HealthKitWriteOwner.resolve(watchWorkoutId: watchWorkoutId).phoneShouldWrite else {
      return nil
    }
    guard isEnabled(), store.isAvailable, let startedAt, endedAt > startedAt,
      let activity = HealthWorkoutActivity.classify(exercises)
    else { return nil }
    let record = HealthWorkoutRecord(
      activityType: activity.activityType, start: startedAt, end: endedAt,
      distances: HealthWorkoutDistance.totals(in: exercises))
    let store = store
    return Task.detached(priority: .utility) {
      do {
        try await store.save(record)
        return true
      } catch {
        SyntaxLog.failure(SyntaxLog.healthKit, "Health workout save", error)
        return false
      }
    }
  }
}
