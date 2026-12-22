import EventKit
import Foundation

final class EventCalendar: ScheduleCalendar {
  private let store = EKEventStore()

  var authorized: Bool { EKEventStore.authorizationStatus(for: .event) == .fullAccess }

  func authorize() async throws -> Bool {
    try await store.requestFullAccessToEvents()
  }

  var choices: [EKCalendar] {
    guard authorized else { return [] }
    return store.calendars(for: .event).filter { $0.allowsContentModifications }
  }

  private func owned(_ binding: CalendarBinding) throws -> EKEvent? {
    guard authorized else { throw CalendarFailure.unavailable }
    guard let calendar = store.calendar(withIdentifier: binding.calendar) else { return nil }
    guard calendar.allowsContentModifications else { throw CalendarFailure.unavailable }
    if let id = binding.eventID, let event = store.event(withIdentifier: id) {
      guard event.calendar.calendarIdentifier == binding.calendar, Self.matches(event, binding)
      else { throw CalendarFailure.ambiguous }
      return event
    }
    let predicate = store.predicateForEvents(
      withStart: binding.start.addingTimeInterval(-86400),
      end: binding.start.addingTimeInterval(172800), calendars: [calendar])
    let found = store.events(matching: predicate).filter { Self.matches($0, binding) }
    guard found.count <= 1 else { throw CalendarFailure.ambiguous }
    return found.first
  }

  static func matches(_ event: EKEvent, _ binding: CalendarBinding) -> Bool {
    guard !event.hasRecurrenceRules, let url = event.url,
      let token = CalendarBinding.token(for: url),
      token == binding.token || token == binding.pendingToken
    else { return false }
    return event.notes?.components(separatedBy: .newlines).contains(url.absoluteString) == true
  }

  func ownedToken(_ binding: CalendarBinding) throws -> UUID? {
    try owned(binding)?.url.flatMap(CalendarBinding.token(for:))
  }

  func save(_ slot: CalendarSlot, binding: CalendarBinding) throws -> String {
    guard authorized, let calendar = store.calendar(withIdentifier: binding.calendar),
      calendar.allowsContentModifications
    else { throw CalendarFailure.unavailable }
    let event = try owned(binding) ?? EKEvent(eventStore: store)
    if Self.configure(event, slot: slot, binding: binding) {
      event.calendar = calendar
      try store.save(event, span: .thisEvent)
    }
    guard let id = event.eventIdentifier else { throw CalendarFailure.unavailable }
    return id
  }

  static func eventEnd(_ slot: CalendarSlot) -> Date {
    slot.allDay ? slot.end.addingTimeInterval(-1) : slot.end
  }

  static func configure(_ event: EKEvent, slot: CalendarSlot, binding: CalendarBinding) -> Bool {
    let title = (slot.entry.status == .completed ? "✅ " : "") + slot.entry.title
    let notes = [slot.details, binding.link].filter { !$0.isEmpty }.joined(separator: "\n")
    let zone: TimeZone? = slot.allDay ? nil : .current
    let end = eventEnd(slot)
    if event.title != title || event.notes != notes || event.startDate != slot.start
      || event.endDate != end || event.isAllDay != slot.allDay || event.timeZone != zone
    {
      event.title = title
      event.notes = notes
      event.url = URL(string: binding.link)
      event.isAllDay = slot.allDay
      event.timeZone = zone
      event.startDate = slot.start
      event.endDate = end
      return true
    }
    return false
  }

  func remove(_ binding: CalendarBinding, after: Date) throws {
    if let event = try owned(binding),
      event.startDate >= (event.isAllDay ? after : max(after, Date()))
    {
      try store.remove(event, span: .thisEvent)
    }
  }
}
