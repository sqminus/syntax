import Foundation

extension ScheduleEntryRecord {
  var calendarKey: String { id.map { "id/" + $0 } ?? "day/" + date }

  func revision() throws -> String {
    FileDigest.sha256(Data(try writeSchedule(entries: [self]).utf8))
  }
}

enum CalendarFailure: Error { case unavailable, ambiguous, invalid }

struct CalendarSlot {
  let entry: ScheduleEntryRecord
  let start: Date
  let end: Date
  let count: Int
  var allDay: Bool { entry.start == nil }

  init(_ entry: ScheduleEntryRecord, count: Int, calendar: Calendar) throws {
    guard let day = PlanningDates.date(entry.date, calendar: calendar),
      let tomorrow = calendar.date(byAdding: .day, value: 1, to: day)
    else { throw CalendarFailure.invalid }
    self.entry = entry
    self.count = count
    if let time = entry.start {
      var parts = calendar.dateComponents([.year, .month, .day], from: day)
      parts.hour = Int(time.prefix(2))
      parts.minute = Int(time.suffix(2))
      guard let instant = calendar.date(from: parts), instant < tomorrow
      else { throw CalendarFailure.invalid }
      start = instant
      end = instant.addingTimeInterval(Double(entry.duration ?? 60) * 60)
    } else {
      start = day
      end = tomorrow
    }
  }

  var details: String {
    var parts: [String] = []
    if count > 0 { parts.append(String(localized: "Exercises: \(count)")) }
    if entry.duration != nil || !allDay {
      parts.append(String(localized: "\(Int(entry.duration ?? 60)) min"))
    }
    return parts.joined(separator: " · ")
  }
}

struct CalendarBinding: Codable {
  let calendar: String
  var token: UUID
  var pendingToken: UUID?
  var pendingRevision: String?
  var eventID: String?
  var start: Date
  var revision: String?
  static let prefix = "https://syntax.fitness/share/start/#"
  var link: String { Self.prefix + (pendingToken ?? token).uuidString }

  mutating func prepareLegacyRevision(_ next: String, provider: ScheduleCalendar) throws {
    if let pendingToken {
      guard pendingRevision != next else { return }
      if try provider.ownedToken(self) == pendingToken {
        token = pendingToken
        revision = pendingRevision
      }
    } else if revision == next {
      return
    }
    pendingToken = UUID()
    pendingRevision = next
  }

  static func token(for url: URL) -> UUID? {
    guard let raw = url.fragment, let id = UUID(uuidString: raw),
      url.absoluteString == prefix + id.uuidString
    else { return nil }
    return id
  }
}

protocol ScheduleCalendar {
  func save(_ slot: CalendarSlot, binding: CalendarBinding) throws -> String
  func remove(_ binding: CalendarBinding, after: Date) throws
  func ownedToken(_ binding: CalendarBinding) throws -> UUID?
}

extension ScheduleCalendar {
  func exists(_ binding: CalendarBinding) throws -> Bool { try ownedToken(binding) != nil }
}

struct CalendarLedger: Codable {
  var selected: String?
  var bindings: [String: CalendarBinding] = [:]

  func resolve(
    _ token: UUID, entries: [ScheduleEntryRecord], today: String,
    provider: ScheduleCalendar
  ) throws -> ScheduleEntryRecord {
    let matches = bindings.filter { $0.value.token == token }
    guard matches.count == 1, let (key, binding) = matches.first,
      selected == binding.calendar, binding.pendingToken == nil, binding.eventID != nil,
      let entry = entries.first(where: { $0.calendarKey == key }),
      entry.status == .planned, entry.date >= today,
      try entry.revision() == binding.revision, try provider.exists(binding)
    else { throw CalendarFailure.invalid }
    return entry
  }

  mutating func publish(
    _ slots: [CalendarSlot], today: Date, horizon: Date, provider: ScheduleCalendar,
    persist: (Self) throws -> Void
  ) throws {
    let keys = Set(slots.map { $0.entry.calendarKey })
    guard keys.count == slots.count else { throw CalendarFailure.ambiguous }
    let wanted = try slots.filter { slot in
      guard slot.entry.status != .skipped, slot.start < horizon else { return false }
      if slot.start >= today { return true }
      guard !slot.allDay, slot.end > today, let binding = bindings[slot.entry.calendarKey],
        binding.calendar == selected, binding.eventID != nil, binding.start == slot.start
      else { return false }
      return try provider.exists(binding)
    }
    let keep = Set(wanted.map { $0.entry.calendarKey })
    for (key, binding) in bindings where binding.calendar != selected || !keep.contains(key) {
      try provider.remove(binding, after: today)
      bindings.removeValue(forKey: key)
      try persist(self)
    }
    guard let selected else { return }
    for slot in wanted {
      let key = slot.entry.calendarKey
      if slot.entry.status == .completed && bindings[key] == nil { continue }
      let revision = try slot.entry.revision()
      var binding =
        bindings[key]
        ?? CalendarBinding(calendar: selected, token: UUID(), start: slot.start, revision: revision)
      if slot.entry.id == nil {
        try binding.prepareLegacyRevision(revision, provider: provider)
      }
      if binding.eventID == nil || binding.pendingToken != nil {
        bindings[key] = binding
        try persist(self)
      }
      binding.eventID = try provider.save(slot, binding: binding)
      binding.start = slot.start
      binding.token = binding.pendingToken ?? binding.token
      binding.pendingToken = nil
      binding.pendingRevision = nil
      binding.revision = revision
      bindings[key] = binding
      try persist(self)
    }
  }
}

extension PlanningVault {
  func checkedEntries(root: URL) async throws -> [ScheduleEntryRecord] {
    guard
      case .success((let data, _)) = await vault.read(
        relativePath: VaultPlanning.schedulePath, root: root),
      let text = String(data: data, encoding: .utf8)
    else { throw CalendarFailure.unavailable }
    let view = readSchedule(markdown: text)
    guard view.errors.isEmpty, view.warnings.isEmpty,
      !view.entries.isEmpty || text.trimmingCharacters(in: .whitespacesAndNewlines) == "# Schedule",
      Set(view.entries.map(\.date)).count == view.entries.count
    else { throw CalendarFailure.invalid }
    return view.entries
  }
}
