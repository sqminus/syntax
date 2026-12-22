import Foundation
import HealthKit

@MainActor
final class WatchHealthSession: NSObject, HKLiveWorkoutBuilderDelegate, HKWorkoutSessionDelegate,
  WatchHealthTracking
{
  var onMetrics: ((Int?, Int?) -> Void)?
  var onStarted: ((WatchHealthAnnouncement) -> Void)?

  private let store = HKHealthStore()
  private var lifecycle = WatchHealthLifecycle()
  private var session: HKWorkoutSession?
  private var builder: HKLiveWorkoutBuilder?
  private var watchWorkoutId: String?
  private var startedAt: Date?
  private var latestHeartRate: Int?
  private var latestCalories: Int?

  var finishSummary: WatchFinishSummary? {
    guard let watchWorkoutId else { return nil }
    return WatchFinishSummary(
      watchWorkoutId: watchWorkoutId,
      startedAt: startedAt.map(WatchProtocolCodec.epochSeconds),
      endedAt: WatchProtocolCodec.epochSeconds(Date()),
      averageHeartRate: WatchHeartRateDisplay.beatsPerMinute(latestHeartRate),
      activeCalories: latestCalories.flatMap { $0 > 0 ? $0 : nil })
  }

  func startIfNeeded(sessionId: String) {
    switch lifecycle.requestStart(sessionId: sessionId) {
    case .ignore:
      return
    case .replace:
      abandonHardware()
      fallthrough
    case .start:
      let generation = lifecycle.generation
      Task { await start(sessionId: sessionId, generation: generation) }
    }
  }

  func finish() {
    stop(.save)
  }

  func discard() {
    stop(.discard)
  }

  private func stop(_ stop: WatchHealthStop) {
    guard let request = lifecycle.requestStop(stop) else { return }
    let builder = self.builder
    let session = self.session
    let endedAt = Date()
    tearDownHardware()
    session?.end()
    Task {
      await Self.close(builder: builder, stop: request.stop, endedAt: endedAt)
      self.lifecycle.markStopped(generation: request.generation)
    }
  }

  private func start(sessionId: String, generation: Int) async {
    guard HKHealthStore.isHealthDataAvailable() else {
      lifecycle.markFailed(sessionId: sessionId, generation: generation)
      return
    }
    guard await authorize() else {
      lifecycle.markFailed(sessionId: sessionId, generation: generation)
      return
    }
    let configuration = HKWorkoutConfiguration()
    configuration.activityType = .traditionalStrengthTraining
    configuration.locationType = .indoor
    do {
      let session = try HKWorkoutSession(healthStore: store, configuration: configuration)
      let builder = session.associatedWorkoutBuilder()
      session.delegate = self
      builder.delegate = self
      builder.dataSource = HKLiveWorkoutDataSource(
        healthStore: store, workoutConfiguration: configuration)
      let start = Date()
      session.startActivity(with: start)
      try await builder.beginCollection(at: start)
      guard
        lifecycle.markRunning(
          sessionId: sessionId, watchWorkoutId: sessionId, generation: generation)
      else {
        session.end()
        builder.discardWorkout()
        return
      }
      self.session = session
      self.builder = builder
      watchWorkoutId = sessionId
      startedAt = start
      onStarted?(
        WatchHealthAnnouncement(
          sessionId: sessionId, watchWorkoutId: sessionId,
          startedAt: WatchProtocolCodec.epochSeconds(start)))
    } catch {
      lifecycle.markFailed(sessionId: sessionId, generation: generation)
    }
  }

  private func authorize() async -> Bool {
    let workout = HKObjectType.workoutType()
    if store.authorizationStatus(for: workout) == .sharingDenied { return false }
    let share: Set<HKSampleType> = [
      workout, HKQuantityType(.heartRate), HKQuantityType(.activeEnergyBurned),
    ]
    let read: Set<HKObjectType> = [
      workout, HKQuantityType(.heartRate), HKQuantityType(.activeEnergyBurned),
    ]
    do {
      try await store.requestAuthorization(toShare: share, read: read)
    } catch {
      return false
    }
    return store.authorizationStatus(for: workout) != .sharingDenied
  }

  nonisolated func workoutBuilder(
    _ workoutBuilder: HKLiveWorkoutBuilder, didCollectDataOf collectedTypes: Set<HKSampleType>
  ) {
    Task { @MainActor in
      self.publishMetrics(from: workoutBuilder)
    }
  }

  nonisolated func workoutBuilderDidCollectEvent(_ workoutBuilder: HKLiveWorkoutBuilder) {}

  nonisolated func workoutSession(
    _ workoutSession: HKWorkoutSession, didChangeTo toState: HKWorkoutSessionState,
    from fromState: HKWorkoutSessionState, date: Date
  ) {}

  nonisolated func workoutSession(
    _ workoutSession: HKWorkoutSession, didFailWithError error: Error
  ) {
    Task { @MainActor in
      self.discard()
    }
  }

  private func publishMetrics(from builder: HKLiveWorkoutBuilder) {
    let heart = WatchHeartRateDisplay.beatsPerMinute(
      builder.statistics(for: HKQuantityType(.heartRate))?
        .mostRecentQuantity()?
        .doubleValue(for: HKUnit.count().unitDivided(by: .minute())))
    let energy = builder.statistics(for: HKQuantityType(.activeEnergyBurned))?
      .sumQuantity()?
      .doubleValue(for: .kilocalorie())
    latestHeartRate = heart ?? latestHeartRate
    latestCalories = energy.map { Int($0.rounded()) } ?? latestCalories
    onMetrics?(latestHeartRate, latestCalories)
  }

  private func abandonHardware() {
    let session = self.session
    let builder = self.builder
    tearDownHardware()
    session?.end()
    builder?.discardWorkout()
  }

  private func tearDownHardware() {
    session = nil
    builder = nil
    watchWorkoutId = nil
    startedAt = nil
    latestHeartRate = nil
    latestCalories = nil
    onMetrics?(nil, nil)
  }

  private static func close(
    builder: HKLiveWorkoutBuilder?, stop: WatchHealthStop, endedAt: Date
  ) async {
    guard let builder else { return }
    try? await builder.endCollection(at: endedAt)
    switch stop {
    case .save:
      _ = try? await builder.finishWorkout()
    case .discard:
      builder.discardWorkout()
    }
  }
}
