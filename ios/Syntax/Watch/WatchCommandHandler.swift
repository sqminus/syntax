import Foundation

/// Applies watch commands on iPhone. Vault Markdown stays on the SDK path.
@MainActor
final class WatchCommandHandler: WatchCommandHandling {
  private let currentWorkout: () -> ActiveWorkoutModel?
  private let bridge: LiveWorkoutBridge
  private let store: WatchCommandIdempotencyStore
  private let now: () -> Date
  private let finisher: WorkoutFinishModel?
  private let turn = WatchCommandTurn()
  private var inFlight: Set<InFlightCommand> = []
  private var inFlightWaiters: [InFlightCommand: [CheckedContinuation<WatchCommandAck, Never>]] =
    [:]
  var suspendBeforeApply: (@MainActor () async -> Void)?

  init(
    currentWorkout: @escaping () -> ActiveWorkoutModel?,
    bridge: LiveWorkoutBridge = .shared,
    store: WatchCommandIdempotencyStore = .applicationSupport(),
    now: @escaping () -> Date = Date.init,
    finisher: WorkoutFinishModel? = nil
  ) {
    self.currentWorkout = currentWorkout
    self.bridge = bridge
    self.store = store
    self.now = now
    self.finisher = finisher
  }

  func currentSnapshot() -> WatchWorkoutSnapshot? {
    currentWorkout().flatMap { WatchSnapshotBuilder.snapshot(from: $0, now: now()) }
  }

  func handle(_ command: WatchWorkoutCommand) async -> WatchCommandAck {
    if let rejection = earlyRejection(command) { return rejection }
    let key = InFlightCommand(sessionId: command.sessionId, commandId: command.commandId)
    if inFlight.contains(key) {
      return await withCheckedContinuation { continuation in
        inFlightWaiters[key, default: []].append(continuation)
      }
    }
    inFlight.insert(key)
    let ack = await applyExclusively(command)
    finishInFlight(key, ack: ack)
    return ack
  }

  func handle(_ batch: WatchCommandBatch) async -> WatchBatchResult {
    if batch.schemaVersion != WatchProtocol.schemaVersion {
      return rejectedBatch(batch, reason: .unknownSchema)
    }
    var results: [WatchCommandAck] = []
    for command in ordered(batch.commands) {
      if command.sessionId != batch.sessionId {
        results.append(
          .rejected(
            commandId: command.commandId, reason: .sessionMismatch, snapshot: currentSnapshot()))
        continue
      }
      results.append(await handle(command))
    }
    return WatchBatchResult(
      schemaVersion: WatchProtocol.schemaVersion, sessionId: batch.sessionId, results: results,
      snapshot: currentSnapshot())
  }

  private func earlyRejection(_ command: WatchWorkoutCommand) -> WatchCommandAck? {
    let snapshot = currentSnapshot()
    if command.schemaVersion != WatchProtocol.schemaVersion {
      return .rejected(commandId: command.commandId, reason: .unknownSchema, snapshot: snapshot)
    }
    if command.commandId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
      return .rejected(commandId: command.commandId, reason: .malformed, snapshot: snapshot)
    }
    return nil
  }

  private func applyExclusively(_ command: WatchWorkoutCommand) async -> WatchCommandAck {
    await turn.acquire()
    let ack = await applyRecorded(command)
    await turn.release()
    return ack
  }

  private func applyRecorded(_ command: WatchWorkoutCommand) async -> WatchCommandAck {
    let snapshot = currentSnapshot()
    if store.contains(commandId: command.commandId, sessionId: command.sessionId) {
      return .duplicate(commandId: command.commandId, snapshot: snapshot)
    }
    if let rejection = sessionRejection(command, snapshot: snapshot) {
      return .rejected(commandId: command.commandId, reason: rejection, snapshot: snapshot)
    }
    if isStale(command) {
      return .rejected(commandId: command.commandId, reason: .staleSequence, snapshot: snapshot)
    }
    guard let workout = currentWorkout() else {
      return .rejected(commandId: command.commandId, reason: .noActiveSession, snapshot: snapshot)
    }
    if let reason = await apply(command.action, to: workout) {
      return .rejected(
        commandId: command.commandId, reason: reason, snapshot: currentSnapshot())
    }
    store.record(
      commandId: command.commandId, sessionId: command.sessionId, sequence: command.sequence)
    return .applied(commandId: command.commandId, snapshot: currentSnapshot())
  }

  private func finishInFlight(_ key: InFlightCommand, ack: WatchCommandAck) {
    inFlight.remove(key)
    let waiters = inFlightWaiters.removeValue(forKey: key) ?? []
    for waiter in waiters {
      waiter.resume(returning: ack)
    }
  }

  private func sessionRejection(
    _ command: WatchWorkoutCommand, snapshot: WatchWorkoutSnapshot?
  ) -> WatchRejectReason? {
    guard let snapshot else { return .noActiveSession }
    if snapshot.sessionId != command.sessionId { return .sessionMismatch }
    return nil
  }

  private func isStale(_ command: WatchWorkoutCommand) -> Bool {
    guard let sequence = command.sequence,
      let last = store.lastSequence(sessionId: command.sessionId)
    else { return false }
    return sequence <= last
  }

  private func apply(
    _ action: WatchWorkoutAction, to workout: ActiveWorkoutModel
  ) async -> WatchRejectReason? {
    await suspendBeforeApply?()
    switch action {
    case .addSet(let set):
      return await addSet(set, to: workout)
    case .adjustRest(let deltaSeconds):
      return await controlRest(.adjustRest(deltaSeconds), on: workout)
    case .skipRest:
      return await controlRest(.skipRest, on: workout)
    case .finishWorkout(let summary):
      if let watchWorkoutId = summary?.watchWorkoutId, let sessionId = workout.session?.activityID {
        WatchHealthOwnership.shared.record(
          sessionId: sessionId.uuidString, watchWorkoutId: watchWorkoutId)
      }
      return await finish(workout)
    }
  }

  private func addSet(
    _ set: WatchAddSet, to workout: ActiveWorkoutModel
  ) async -> WatchRejectReason? {
    guard let exercise = resolveExercise(set, in: workout) else { return .unknownExercise }
    guard let spec = spec(from: set) else { return .invalidSet }
    workout.liveWorkout.activate(bridge: bridge)
    let saved = await workout.applyFocusCommand(.addSet(exerciseIndex: exercise.index, draft: spec))
    return saved ? nil : .notSaved
  }

  private func controlRest(
    _ action: LiveWorkoutAction, on workout: ActiveWorkoutModel
  ) async -> WatchRejectReason? {
    guard let session = workout.session else { return .noActiveSession }
    if case .adjustRest(let delta) = action, !allowedRestDelta(delta, session: session) {
      return session.restDeadline == nil ? .noActiveRest : .invalidRestDelta
    }
    if case .skipRest = action, session.remainingRestSeconds(at: now()) == 0 {
      return .noActiveRest
    }
    workout.liveWorkout.activate(bridge: bridge)
    let before = session.restDeadline
    await bridge.perform(action, sessionID: session.activityID)
    if session.restDeadline == before { return .noActiveRest }
    return nil
  }

  private func finish(_ workout: ActiveWorkoutModel) async -> WatchRejectReason? {
    guard workout.canFinishWorkout else { return .cannotFinish }
    await workout.finish(using: finisher)
    return workout.session == nil ? nil : .notSaved
  }

  private func resolveExercise(
    _ set: WatchAddSet, in workout: ActiveWorkoutModel
  ) -> ExerciseRecord? {
    let exercises = workout.document?.exercises ?? []
    if let index = set.exerciseIndex {
      return exercises.first { Int($0.index) == index }
    }
    guard let exerciseId = set.exerciseId, !exerciseId.isEmpty else { return nil }
    if let index = UInt32(exerciseId) {
      return exercises.first { $0.index == index }
    }
    return exercises.first { $0.name == exerciseId }
  }

  private func spec(from set: WatchAddSet) -> SetSpec? {
    WatchSetMapping.spec(from: set)
  }

  private func allowedRestDelta(_ delta: Int, session: WorkoutSession) -> Bool {
    let remaining = session.remainingRestSeconds(at: now())
    if remaining > 0 {
      return delta == WatchProtocol.restNudgeSeconds || delta == -WatchProtocol.restNudgeSeconds
    }
    return delta == WatchProtocol.restExtendSeconds && session.restDeadline != nil
  }

  private func ordered(_ commands: [WatchWorkoutCommand]) -> [WatchWorkoutCommand] {
    guard commands.allSatisfy({ $0.sequence != nil }) else { return commands }
    return commands.sorted { ($0.sequence ?? 0) < ($1.sequence ?? 0) }
  }

  private func rejectedBatch(
    _ batch: WatchCommandBatch, reason: WatchRejectReason
  ) -> WatchBatchResult {
    WatchBatchResult(
      schemaVersion: WatchProtocol.schemaVersion, sessionId: batch.sessionId,
      results: batch.commands.map {
        .rejected(commandId: $0.commandId, reason: reason, snapshot: currentSnapshot())
      },
      snapshot: currentSnapshot())
  }
}

private struct InFlightCommand: Hashable {
  var sessionId: String
  var commandId: String
}

private actor WatchCommandTurn {
  private var busy = false
  private var waiters: [CheckedContinuation<Void, Never>] = []

  func acquire() async {
    if !busy {
      busy = true
      return
    }
    await withCheckedContinuation { continuation in
      waiters.append(continuation)
    }
  }

  func release() {
    guard let next = waiters.first else {
      busy = false
      return
    }
    waiters.removeFirst()
    next.resume()
  }
}
