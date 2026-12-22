import EventKit
import SwiftUI

@MainActor
@Observable
final class CalendarPublisher {
  static let shared = CalendarPublisher()
  @ObservationIgnored private lazy var provider = EventCalendar()
  private var generation = 0
  var calendars: [EKCalendar] = []
  var selected: String?
  var failed = false
  var needsAccess = false

  private func file(_ key: String) throws -> URL {
    var folder = try FileManager.default.url(
      for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true
    )
    .appending(path: "DeviceCalendars")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    var values = URLResourceValues()
    values.isExcludedFromBackup = true
    try folder.setResourceValues(values)
    return folder.appending(path: FileDigest.sha256(Data(key.utf8)))
  }

  private func load(_ file: URL) throws -> CalendarLedger {
    do {
      return try JSONDecoder().decode(CalendarLedger.self, from: Data(contentsOf: file))
    } catch CocoaError.fileReadNoSuchFile { return CalendarLedger() }
  }

  func authorize(_ vault: VaultStore) async {
    do {
      guard try await provider.authorize() else {
        needsAccess = true
        return
      }
      await refresh(vault, settings: true)
      if calendars.isEmpty { failed = true }
    } catch { needsAccess = true }
  }

  func refresh(_ vault: VaultStore, change: String? = nil, settings: Bool = false) async {
    guard let root = await vault.openRoot(), let key = await vault.calendarVaultKey(),
      await vault.isOpen(root: root)
    else { return }
    generation += 1
    let request = generation
    do {
      let url = try file(key)
      var ledger = try load(url)
      func persist(_ value: CalendarLedger) throws {
        try JSONEncoder().encode(value).write(to: url, options: .atomic)
      }
      if let change {
        ledger.selected = change.isEmpty ? nil : change
        try persist(ledger)
      }
      selected = ledger.selected
      failed = false
      if !settings && selected == nil && ledger.bindings.isEmpty {
        needsAccess = false
        return
      }
      calendars = provider.choices
      needsAccess = !provider.authorized && (selected != nil || !ledger.bindings.isEmpty)
      guard selected != nil || !ledger.bindings.isEmpty else { return }
      guard provider.authorized else { return }
      try await publish(vault, root: root, request: request, ledger: &ledger, persist: persist)
    } catch {
      if request == generation { failed = true }
    }
  }

  private func publish(
    _ vault: VaultStore, root: URL, request: Int,
    ledger: inout CalendarLedger, persist: (CalendarLedger) throws -> Void
  ) async throws {
    let planning = PlanningVault(vault: vault)
    let calendar = Calendar(identifier: .gregorian)
    let today = calendar.startOfDay(for: .now)
    guard let yesterday = calendar.date(byAdding: .day, value: -1, to: today),
      let horizon = calendar.date(byAdding: .day, value: 28, to: today)
    else { throw CalendarFailure.invalid }
    var slots: [CalendarSlot] = []
    if let selected = ledger.selected {
      guard calendars.contains(where: { $0.calendarIdentifier == selected })
      else { throw CalendarFailure.unavailable }
      let entries = try await planning.checkedEntries(root: root)
      for entry in entries
      where
        (entry.date >= PlanningDates.dayKey(today, calendar: calendar)
        || (entry.date == PlanningDates.dayKey(yesterday, calendar: calendar)
          && ledger.bindings[entry.calendarKey] != nil))
        && entry.date < PlanningDates.dayKey(horizon, calendar: calendar)
      {
        let count = await planning.session(for: entry, goals: []).exercises.count
        slots.append(try CalendarSlot(entry, count: count, calendar: calendar))
      }
      guard try await planning.checkedEntries(root: root) == entries else {
        throw CalendarFailure.invalid
      }
    }
    guard await vault.isOpen(root: root), generation == request, !Task.isCancelled else { return }
    try ledger.publish(slots, today: today, horizon: horizon, provider: provider, persist: persist)
  }

  func resolve(_ token: UUID, vault: VaultStore, root: URL) async throws -> ScheduledSession {
    let planning = PlanningVault(vault: vault)
    let entries = try await planning.checkedEntries(root: root)
    guard let key = await vault.calendarVaultKey(), await vault.isOpen(root: root)
    else { throw CalendarFailure.invalid }
    let ledger = try load(file(key))
    let entry = try ledger.resolve(
      token, entries: entries, today: PlanningDates.dayKey(.now),
      provider: provider)
    let session = await planning.session(for: entry, goals: [])
    guard !session.exercises.isEmpty, try await planning.checkedEntries(root: root) == entries,
      try load(file(key)).selected == ledger.selected, await vault.isOpen(root: root)
    else { throw CalendarFailure.invalid }
    return session
  }
}

struct CalendarSettings: View {
  let vault: VaultStore
  @State private var publisher = CalendarPublisher.shared
  @Environment(\.openURL) private var openURL

  var body: some View {
    Section("Workout calendar") {
      if publisher.calendars.isEmpty {
        Button("Choose a calendar") { Task { await publisher.authorize(vault) } }
      } else {
        Picker(
          "Publish to",
          selection: Binding(
            get: { publisher.selected ?? "" },
            set: { value in Task { await publisher.refresh(vault, change: value) } }
          )
        ) {
          Text("Off").tag("")
          if let selected = publisher.selected,
            !publisher.calendars.contains(where: { $0.calendarIdentifier == selected })
          {
            Text("Calendar unavailable").tag(selected)
          }
          ForEach(publisher.calendars, id: \.calendarIdentifier) { calendar in
            Text("\(calendar.title) · \(calendar.source.title)").tag(calendar.calendarIdentifier)
          }
        }
      }
      if publisher.needsAccess {
        Button("Allow full calendar access in Settings") {
          if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
        }
      }
      if publisher.failed || publisher.needsAccess {
        Text("Calendar sync paused.")
        Button("Retry sync") { Task { await publisher.refresh(vault) } }
      }
    }
    .task { await publisher.refresh(vault, settings: true) }
  }
}
