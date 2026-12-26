import Foundation
import Observation

/// Remembers which workout file was started from `next.md`, and which bytes it
/// was started from, across a relaunch mid-workout.
struct UpNextLink: @unchecked Sendable {
  var defaults: UserDefaults = .standard
  var key = "upNextStartedWorkout"

  func record(path: String, sha256: String) {
    defaults.set([pathKey: path, shaKey: sha256], forKey: key)
  }

  /// The `next.md` digest the workout at `path` was started from.
  func startedDigest(for path: String) -> String? {
    guard let stored = defaults.dictionary(forKey: key) as? [String: String],
      stored[pathKey] == path
    else { return nil }
    return stored[shaKey]
  }

  func clear() {
    defaults.removeObject(forKey: key)
  }

  private var pathKey: String { "path" }
  private var shaKey: String { "sha256" }
}

/// Remembers which workout file was started from a `schedule.md` day.
struct ScheduleLink: @unchecked Sendable {
  var defaults: UserDefaults = .standard
  var key = "scheduleStartedWorkout"

  func record(path: String, date: String, revision: String?, vaultKey: String?) {
    guard let revision, let vaultKey else {
      clear()
      return
    }
    defaults.set(
      [pathKey: path, dateKey: date, "revision": revision, "vault": vaultKey], forKey: key)
  }

  func revision(for path: String, vaultKey: String?) -> String? {
    guard let vaultKey, let stored = defaults.dictionary(forKey: key) as? [String: String],
      stored[pathKey] == path, stored["vault"] == vaultKey
    else { return nil }
    return stored["revision"]
  }

  func startedDate(for path: String) -> String? {
    guard let stored = defaults.dictionary(forKey: key) as? [String: String],
      stored[pathKey] == path
    else { return nil }
    return stored[dateKey]
  }

  func clear() {
    defaults.removeObject(forKey: key)
  }

  private var pathKey: String { "path" }
  private var dateKey: String { "date" }
}

/// Up Next on Train: `next.md`, or else the next planned `schedule.md` day.
@MainActor
@Observable
final class UpNextStore {
  private(set) var loaded: NextWorkoutVault.Loaded?
  private(set) var scheduled: ScheduledSession?
  private(set) var lastClearError: String?
  @ObservationIgnored let link: UpNextLink
  @ObservationIgnored let scheduleLink: ScheduleLink
  @ObservationIgnored var today: () -> Date = { .now }

  init(link: UpNextLink = UpNextLink(), scheduleLink: ScheduleLink = ScheduleLink()) {
    self.link = link
    self.scheduleLink = scheduleLink
  }

  var next: NextWorkoutFile? { loaded?.file }
  var hasPlan: Bool { loaded != nil || scheduled != nil }

  func reload(vault: VaultStore?) async {
    guard let vault else {
      loaded = nil
      scheduled = nil
      return
    }
    loaded = await NextWorkoutVault(vault: vault).load()
    scheduled = loaded == nil ? await PlanningVault(vault: vault).nextPlanned(today: today()) : nil
  }

  /// Marks the `schedule.md` day completed once the workout started from it is saved.
  @discardableResult
  func scheduledWorkoutFinished(path: String, vault: VaultStore?) async -> Bool {
    guard let date = scheduleLink.startedDate(for: path), let vault else { return false }
    guard
      let revision = scheduleLink.revision(for: path, vaultKey: await vault.calendarVaultKey())
    else {
      scheduleLink.clear()
      return false
    }
    let marked = await PlanningVault(vault: vault).markCompleted(date: date, revision: revision)
    if marked { await CalendarPublisher.shared.refresh(vault) }
    scheduleLink.clear()
    await reload(vault: vault)
    return marked
  }

  @discardableResult
  func clear(vault: VaultStore?, root: URL?) async -> Bool {
    lastClearError = nil
    guard let vault, let root else { return false }
    let result = await NextWorkoutVault(vault: vault).clear(root: root)
    switch result {
    case .success(.deleted), .success(.missingFile):
      loaded = nil
      return true
    case .failure(.cancelled):
      return false
    default:
      lastClearError = HistoryDeleteCopy.message(for: result)
      return false
    }
  }

  /// Removes `next.md` once the workout started from it is saved. A plan that
  /// was replaced during the workout is a new plan, so it stays.
  @discardableResult
  func workoutFinished(path: String, vault: VaultStore?, root: URL?) async -> Bool {
    guard let started = link.startedDigest(for: path), let vault, let root else { return false }
    let result = await vault.deleteNextWorkout(root: root, expectedSHA256: started)
    guard link.startedDigest(for: path) == started else { return result == .success(.deleted) }
    switch result {
    case .success(.deleted), .success(.missingFile):
      loaded = nil
    case .success(.changed(let data, let digest)):
      loaded = NextWorkoutVault.Loaded(data: data, sha256: digest)
    case .failure:
      return false
    }
    link.clear()
    return result == .success(.deleted)
  }
}
