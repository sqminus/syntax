import Foundation
import Observation
import SwiftUI
import UserNotifications

private enum WorkoutNotificationID {
  static let restEnded = "syntax-rest-ended"
  static let setTargetPrefix = "syntax-set-target-"

  static func matches(_ id: String) -> Bool {
    id == restEnded || id.hasPrefix(setTargetPrefix)
  }
}

@MainActor @Observable
final class WorkoutNotificationDelegate: NSObject, UNUserNotificationCenterDelegate {
  static let shared = WorkoutNotificationDelegate()
  var requestsResume = false
  var workoutIsPresented = false

  func register() {
    UNUserNotificationCenter.current().delegate = self
  }

  nonisolated func userNotificationCenter(
    _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse
  ) async {
    guard response.actionIdentifier == UNNotificationDefaultActionIdentifier,
      WorkoutNotificationID.matches(response.notification.request.identifier)
    else { return }
    await MainActor.run { requestsResume = true }
  }

  nonisolated func userNotificationCenter(
    _ center: UNUserNotificationCenter, willPresent notification: UNNotification
  ) async -> UNNotificationPresentationOptions {
    guard WorkoutNotificationID.matches(notification.request.identifier) else { return [] }
    return await MainActor.run { workoutIsPresented ? [] : [.banner, .sound] }
  }
}

protocol RestNotificationAuthorization {
  func request() async -> Bool
}

protocol RestNotificationScheduling {
  func schedule(after seconds: TimeInterval) async
  func cancel() async
}

struct SystemRestNotificationAuthorization: RestNotificationAuthorization {
  func request() async -> Bool {
    (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]))
      ?? false
  }
}

struct SystemRestNotificationScheduler: RestNotificationScheduling {
  private let identifier = WorkoutNotificationID.restEnded

  func schedule(after seconds: TimeInterval) async {
    let content = UNMutableNotificationContent()
    content.title = "Rest is over"
    content.body = "Time for the next set."
    content.sound = .default
    let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, seconds), repeats: false)
    let request = UNNotificationRequest(identifier: identifier, content: content, trigger: trigger)
    try? await UNUserNotificationCenter.current().add(request)
  }

  func cancel() async {
    UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [
      identifier
    ])
  }
}

protocol RestPermissionStoring {
  func choice() -> Int?
  func save(_ choice: Int)
}

struct LocalRestPermissionStore: RestPermissionStoring {
  private let key = "rest.notification.permission"
  func choice() -> Int? { UserDefaults.standard.object(forKey: key) as? Int }
  func save(_ choice: Int) { UserDefaults.standard.set(choice, forKey: key) }
}

@MainActor @Observable final class RestNotifications {
  enum Permission: Int { case unexplained, notNow, denied, allowed }
  private(set) var permission: Permission = .unexplained
  var showsExplanation = false
  var showsRestEnded = false
  private let authorization: any RestNotificationAuthorization
  private let scheduler: any RestNotificationScheduling
  private let permissions: any RestPermissionStoring
  private var setTargetRequest: (id: String, task: Task<Void, Never>)?

  init(
    authorization: any RestNotificationAuthorization = SystemRestNotificationAuthorization(),
    scheduler: any RestNotificationScheduling = SystemRestNotificationScheduler(),
    permissions: any RestPermissionStoring = LocalRestPermissionStore()
  ) {
    self.authorization = authorization
    self.scheduler = scheduler
    self.permissions = permissions
    if let choice = permissions.choice(), let saved = Permission(rawValue: choice) {
      permission = saved
    }
  }

  var canOfferPermission: Bool { permission == .unexplained || permission == .notNow }

  func offerPermission() {
    if canOfferPermission { showsExplanation = true }
  }

  func notNow() {
    permission = .notNow
    permissions.save(permission.rawValue)
    showsExplanation = false
  }

  func allow() async {
    showsExplanation = false
    permission = await authorization.request() ? .allowed : .denied
    permissions.save(permission.rawValue)
  }

  func schedule(after seconds: TimeInterval) async {
    guard permission == .allowed else { return }
    await scheduler.schedule(after: seconds)
  }

  func skip() async {
    await scheduler.cancel()
  }

  func scheduleSetTarget(at deadline: Date, exercise: String) {
    cancelSetTarget()
    guard permission == .allowed else { return }
    let id = "\(WorkoutNotificationID.setTargetPrefix)\(UUID().uuidString)"
    let task = Task {
      let seconds = deadline.timeIntervalSinceNow
      guard !Task.isCancelled, seconds > 0 else { return }
      let center = UNUserNotificationCenter.current()
      let content = UNMutableNotificationContent()
      content.title = "Target hit"
      content.body = exercise
      content.sound = .default
      let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, seconds), repeats: false)
      let request = UNNotificationRequest(identifier: id, content: content, trigger: trigger)
      try? await center.add(request)
      if Task.isCancelled { center.removePendingNotificationRequests(withIdentifiers: [id]) }
    }
    setTargetRequest = (id, task)
  }

  func cancelSetTarget() {
    guard let request = setTargetRequest else { return }
    setTargetRequest = nil
    request.task.cancel()
    UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [
      request.id
    ])
  }

  func ended(inForeground: Bool) {
    if inForeground { showsRestEnded = true }
  }

  func returnedToForeground(after deadline: Date, now: Date) {
    if permission != .allowed && WorkoutClock.restEnded(deadline: deadline, now: now) {
      showsRestEnded = true
    }
  }
}

struct RestNotificationAlerts: ViewModifier {
  @Environment(\.scenePhase) private var scenePhase
  let notifications: RestNotifications
  let rest: RestTimerModel?
  var setTimer: SetTimerModel? = nil

  func body(content: Content) -> some View {
    content
      .onChange(of: scenePhase) { _, phase in
        // A backgrounded scene cannot present this alert, so the return to
        // active is what shows it after a denied or deferred permission.
        guard phase == .active, let rest, let deadline = rest.promptDeadline else { return }
        if rest.deadline != nil {
          rest.tick(inForeground: true)
        } else if !notifications.showsRestEnded {
          notifications.returnedToForeground(after: deadline, now: .now)
          if notifications.showsRestEnded { RestTimerModel.Cue.completed.play() }
        }
      }
      .alert(
        "Timer notifications",
        isPresented: Binding(
          get: { notifications.showsExplanation },
          set: { notifications.showsExplanation = $0 }
        )
      ) {
        Button("Not now") { notifications.notNow() }
        Button("Continue") {
          Task {
            await notifications.allow()
            setTimer?.scheduleTargetAlert()
            if let rest {
              let remaining = rest.remaining(at: .now)
              if remaining > 0 { await notifications.schedule(after: Double(remaining)) }
            }
          }
        }
      } message: {
        Text("Allow notifications when your rest ends or you reach a timed set target?")
      }
      .onChange(of: notifications.showsRestEnded) { _, ended in
        guard ended else { return }
        notifications.showsRestEnded = false
        rest?.acknowledgeEnded()
      }
  }
}
