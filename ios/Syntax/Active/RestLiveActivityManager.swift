import ActivityKit
import Foundation

typealias WorkoutActivityState = RestActivityAttributes.ContentState

@MainActor protocol RestActivityHosting {
  var areActivitiesEnabled: Bool { get }
  func state(for sessionID: UUID) -> WorkoutActivityState?
  func start(sessionID: UUID, state: WorkoutActivityState) -> Bool
  func update(sessionID: UUID, state: WorkoutActivityState) async
  func end(sessionID: UUID) async
  func endAll(keeping sessionID: UUID?) async
}

@MainActor protocol RestLiveActivityControlling: AnyObject {
  func show(sessionID: UUID, state: WorkoutActivityState) async
  func end(sessionID: UUID) async
  func endAll(keeping sessionID: UUID?) async
}

struct SystemRestActivityHost: RestActivityHosting {
  var areActivitiesEnabled: Bool { ActivityAuthorizationInfo().areActivitiesEnabled }

  func state(for sessionID: UUID) -> WorkoutActivityState? {
    activity(for: sessionID)?.content.state
  }

  func start(sessionID: UUID, state: WorkoutActivityState) -> Bool {
    let content = ActivityContent(state: state, staleDate: state.staleDate)
    let attributes = RestActivityAttributes(sessionID: sessionID)
    return (try? Activity.request(attributes: attributes, content: content)) != nil
  }

  func update(sessionID: UUID, state: WorkoutActivityState) async {
    let content = ActivityContent(state: state, staleDate: state.staleDate)
    await activity(for: sessionID)?.update(content)
  }

  func end(sessionID: UUID) async {
    for activity in Activity<RestActivityAttributes>.activities
    where activity.attributes.sessionID == sessionID {
      await activity.end(nil, dismissalPolicy: .immediate)
    }
  }

  func endAll(keeping sessionID: UUID? = nil) async {
    for activity in Activity<RestActivityAttributes>.activities
    where activity.attributes.sessionID != sessionID {
      await activity.end(nil, dismissalPolicy: .immediate)
    }
  }

  private func activity(for sessionID: UUID) -> Activity<RestActivityAttributes>? {
    Activity<RestActivityAttributes>.activities.first {
      $0.attributes.sessionID == sessionID
    }
  }
}

@MainActor final class RestLiveActivityManager: RestLiveActivityControlling {
  static let shared = RestLiveActivityManager(host: SystemRestActivityHost())

  private let turn = ReorderTurn()
  private let host: any RestActivityHosting
  private var lastStartedSession: UUID?

  init(host: any RestActivityHosting) {
    self.host = host
  }

  func state(for sessionID: UUID) -> WorkoutActivityState? {
    host.state(for: sessionID)
  }

  func show(sessionID: UUID, state: WorkoutActivityState) async {
    await turn.acquire()
    await showInTurn(sessionID: sessionID, state: state)
    await turn.release()
  }

  func end(sessionID: UUID) async {
    await turn.acquire()
    await host.end(sessionID: sessionID)
    if lastStartedSession == sessionID { lastStartedSession = nil }
    await turn.release()
  }

  func updateExisting(sessionID: UUID, state: WorkoutActivityState) async {
    await turn.acquire()
    await host.update(sessionID: sessionID, state: state)
    await turn.release()
  }

  func endAll(keeping sessionID: UUID? = nil) async {
    await turn.acquire()
    await endAllInTurn(keeping: sessionID)
    await turn.release()
  }

  private func endAllInTurn(keeping sessionID: UUID?) async {
    await host.endAll(keeping: sessionID)
    if lastStartedSession != sessionID { lastStartedSession = nil }
  }

  private func showInTurn(sessionID: UUID, state: WorkoutActivityState) async {
    guard host.areActivitiesEnabled else { return }
    if let current = host.state(for: sessionID) {
      lastStartedSession = sessionID
      if current != state { await host.update(sessionID: sessionID, state: state) }
    } else if lastStartedSession != sessionID {
      await endAllInTurn(keeping: sessionID)
      if host.start(sessionID: sessionID, state: state) { lastStartedSession = sessionID }
    }
  }
}
