import Foundation

@MainActor
final class GarminWatchSession {
  private var handler: WatchCommandHandler?
  private var bridge: GarminWatchBridge?
  private weak var workout: ActiveWorkoutModel?

  func attach(workout: ActiveWorkoutModel, finishModel: WorkoutFinishModel) {
    self.workout = workout
    let handler = WatchCommandHandler(
      currentWorkout: { [weak workout] in workout },
      finisher: finishModel)
    let transport = ConnectIQGarminWatchTransport.shared
    transport.onReady = { [weak self] in self?.workoutDidChange() }
    let bridge = GarminWatchBridge(handler: handler, transport: transport)
    self.handler = handler
    self.bridge = bridge
    bridge.start()
    Task { await bridge.pushCurrentSnapshot() }
  }

  func workoutDidChange() {
    Task { await bridge?.pushCurrentSnapshot() }
  }
}
