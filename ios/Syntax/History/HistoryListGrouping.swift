import Foundation

struct HistoryCardFacts: Equatable, Identifiable, Sendable {
  var fileName: String
  var title: String
  var dateLabel: String
  var dayNumber: String = ""
  var weekday: String = ""
  var duration: String
  var setCount: Int
  var volumeKilograms: Double
  var exerciseNames: [String]
  var muscles: Set<MuscleGroup>
  var monthKey: String
  var monthTitle: String

  var searchFields: [String] = []

  var id: String { fileName }
}

struct HistoryMonthSection: Equatable, Identifiable, Sendable {
  var key: String
  var title: String
  var workoutCount: Int
  var setCount: Int
  var volumeKilograms: Double
  var cards: [HistoryCardFacts]

  var id: String { key }

  var summary: String { summary(unit: .kilograms) }

  func summary(unit: WeightUnit) -> String {
    let workouts = HistoryListCopy.count(workoutCount, one: "workout", many: "workouts")
    guard volumeKilograms > 0 else { return workouts }
    let volume = HistoryVolumeText.text(
      WorkoutWorkingLoad.display(volumeKilograms, unit: unit), unit: unit)
    return "\(workouts) · \(volume)"
  }
}

enum HistoryListCopy {
  static let searchPrompt = String(localized: "Search workouts")
  static let noMatches = String(localized: "No matching workouts.")

  static func count(_ count: Int, one: String, many: String) -> String {
    switch one {
    case "workout":
      count == 1 ? String(localized: "1 workout") : String(localized: "\(count) workouts")
    case "exercise": HistoryCopy.exerciseCount(count)
    case "set": count == 1 ? String(localized: "1 set") : String(localized: "\(count) sets")
    case "working set":
      count == 1 ? String(localized: "1 working set") : String(localized: "\(count) working sets")
    case "rep": count == 1 ? String(localized: "1 rep") : String(localized: "\(count) reps")
    default: "\(count) \(count == 1 ? one : many)"
    }
  }
}

enum HistoryCardText {
  static func stats(_ card: HistoryCardFacts, unit: WeightUnit = .kilograms) -> String {
    ([card.dateLabel] + metricParts(card, unit: unit, setNoun: "working set")).joined(
      separator: " · ")
  }

  static func metrics(_ card: HistoryCardFacts, unit: WeightUnit = .kilograms) -> String {
    metricParts(card, unit: unit, setNoun: "set").joined(separator: " · ")
  }

  private static func metricParts(
    _ card: HistoryCardFacts, unit: WeightUnit, setNoun: String
  ) -> [String] {
    var parts: [String] = []
    if !card.duration.isEmpty {
      parts.append(card.duration)
    }
    parts.append(HistoryListCopy.count(card.setCount, one: setNoun, many: "\(setNoun)s"))
    // Cardio and bodyweight sessions have no lifted volume; "0 kg" reads as an error.
    if card.volumeKilograms > 0 {
      parts.append(
        HistoryVolumeText.text(
          WorkoutWorkingLoad.display(card.volumeKilograms, unit: unit), unit: unit))
    }
    return parts
  }

  static func names(_ card: HistoryCardFacts) -> String {
    card.exerciseNames.map(ExerciseCatalog.localizedTitle).joined(separator: " · ")
  }
}

enum HistoryListGrouping {
  static func sections(
    workouts: [HistoryWorkout],
    catalog: [CatalogExercise],
    query: String,
    muscle: MuscleGroup? = nil
  ) -> [HistoryMonthSection] {
    sections(
      cards: cards(from: HistoryListModel.ordered(workouts), catalog: catalog),
      query: query, muscle: muscle)
  }

  static func sections(
    cards: [HistoryCardFacts], query: String, muscle: MuscleGroup? = nil
  ) -> [HistoryMonthSection] {
    months(from: matching(cards, query: query, muscle: muscle))
  }

  static func matching(
    _ cards: [HistoryCardFacts], query: String, muscle: MuscleGroup? = nil
  ) -> [HistoryCardFacts] {
    let needle = normalize(query)
    return cards.filter { card in
      if let muscle, !card.muscles.contains(muscle) { return false }
      return needle.isEmpty || card.searchFields.contains { $0.contains(needle) }
    }
  }

  static func cards(
    from ordered: [HistoryWorkout], catalog: [CatalogExercise]
  ) -> [HistoryCardFacts] {
    let groups = Self.groups(in: catalog)
    return ordered.map { card($0, groups: groups) }
  }

  private static func card(
    _ workout: HistoryWorkout, groups: [String: MuscleGroup]
  ) -> HistoryCardFacts {
    let names = workout.parsed?.exercises.map(\.name) ?? []
    let totals = Self.totals(workout)
    let placed = HistoryDateText.placement(workout.headingDate)
    return HistoryCardFacts(
      fileName: workout.fileName,
      title: workout.title,
      dateLabel: placed.label,
      dayNumber: placed.dayNumber,
      weekday: placed.weekday,
      duration: HistoryDurationText.display(Self.duration(workout)),
      setCount: totals.sets,
      volumeKilograms: totals.volume,
      exerciseNames: names,
      muscles: Self.muscles(names, groups: groups),
      monthKey: placed.monthKey,
      monthTitle: placed.monthTitle,
      searchFields: ([workout.title] + names.flatMap { ExerciseCatalog.historySearchNames(for: $0) })
        .map(
          normalize)
    )
  }

  private static func months(from cards: [HistoryCardFacts]) -> [HistoryMonthSection] {
    var keys: [String] = []
    var grouped: [String: [HistoryCardFacts]] = [:]
    for card in cards {
      if grouped[card.monthKey] == nil { keys.append(card.monthKey) }
      grouped[card.monthKey, default: []].append(card)
    }
    return keys.compactMap { key in
      guard let cards = grouped[key], let first = cards.first else { return nil }
      return HistoryMonthSection(
        key: key, title: first.monthTitle, workoutCount: cards.count,
        setCount: cards.reduce(0) { $0 + $1.setCount },
        volumeKilograms: cards.reduce(0) { $0 + $1.volumeKilograms }, cards: cards)
    }
  }

  private static func groups(in catalog: [CatalogExercise]) -> [String: MuscleGroup] {
    var map: [String: MuscleGroup] = [:]
    for exercise in catalog {
      let key = Self.normalize(exercise.name)
      guard !key.isEmpty, map[key] == nil else { continue }
      map[key] = exercise.muscleGroup
    }
    return map
  }

  private static func muscles(
    _ names: [String], groups: [String: MuscleGroup]
  ) -> Set<MuscleGroup> {
    var found: Set<MuscleGroup> = []
    for name in names {
      if let group = groups[Self.normalize(name)] {
        found.insert(group)
      }
    }
    return found
  }

  static func duration(_ workout: HistoryWorkout) -> String? {
    workout.parsed?.metadata.first { entry in
      entry.key.caseInsensitiveCompare("duration") == .orderedSame
    }?.value
  }

  private static func totals(_ workout: HistoryWorkout) -> WorkingTotals {
    var totals = WorkingTotals()
    for exercise in workout.parsed?.exercises ?? [] {
      Self.record(exercise, into: &totals)
    }
    return totals
  }

  // Warmup sets stay out of the card count and the month total.
  private static func record(_ exercise: ExerciseRecord, into totals: inout WorkingTotals) {
    for set in exercise.sets where !set.warmup {
      totals.sets += 1
      totals.volume += WorkoutWorkingLoad.volume(set)
    }
  }

  private static func normalize(_ text: String) -> String {
    text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
  }
}

private struct WorkingTotals {
  var sets = 0
  var volume = 0.0
}

enum HistoryVolumeText {
  private static let compactFrom = 1000.0

  static func kilograms(_ value: Double) -> String {
    text(value, unit: .kilograms)
  }

  static func text(_ value: Double, unit: WeightUnit) -> String {
    guard value.isFinite, value > 0 else { return "0 \(unit.rawValue)" }
    return "\(Self.compact(value)) \(unit.rawValue)"
  }

  private static func compact(_ value: Double) -> String {
    if value >= Self.compactFrom {
      return Self.thousands(value / Self.compactFrom)
    }
    return String(Int(value.rounded()))
  }

  private static func thousands(_ scaled: Double) -> String {
    let text = String(format: "%.1f", locale: Locale(identifier: "en_US_POSIX"), scaled)
    let trimmed = text.hasSuffix(".0") ? String(text.dropLast(2)) : text
    return trimmed + "k"
  }
}

enum HistoryDurationText {
  private static let minutesPerHour = 60
  private static let secondsPerMinute = 60

  static func display(_ raw: String?) -> String {
    let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    guard !trimmed.isEmpty else { return "" }
    if let seconds = canonicalSeconds(trimmed), seconds < secondsPerMinute {
      return "\(seconds) \(seconds == 1 ? "second" : "seconds")"
    }
    let minutes = Self.minutes(in: trimmed)
    guard minutes > 0 else { return trimmed }
    return Self.phrase(minutes)
  }

  // The chart adds the same duration text the card shows, as a minute count.
  static func minutes(_ raw: String?) -> Int {
    let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    guard !trimmed.isEmpty else { return 0 }
    return Self.minutes(in: trimmed)
  }

  private static func minutes(in raw: String) -> Int {
    let text = raw.lowercased()
    if let seconds = canonicalSeconds(text) {
      guard seconds >= secondsPerMinute else { return 0 }
      return WorkoutClock.roundedMinutes(elapsedSeconds: seconds)
    }
    if let clock = Self.clockMinutes(text) { return clock }
    let hours = Self.amount(text, marker: "h")
    let minutes = Self.amount(text, marker: "m")
    if hours == 0, minutes == 0 {
      return Self.plain(text)
    }
    return Int((hours * Double(Self.minutesPerHour) + minutes).rounded())
  }

  private static func canonicalSeconds(_ text: String) -> UInt32? {
    guard text.last == "s" else { return nil }
    return UInt32(text.dropLast())
  }

  private static func phrase(_ minutes: Int) -> String {
    if minutes < Self.minutesPerHour {
      let word = minutes == 1 ? "minute" : "minutes"
      return "\(minutes) \(word)"
    }
    let hours = minutes / Self.minutesPerHour
    let remain = minutes % Self.minutesPerHour
    if remain == 0 { return "\(hours)h" }
    return "\(hours)h \(remain)m"
  }

  private static func clockMinutes(_ text: String) -> Int? {
    guard text.contains(":"), text.allSatisfy({ $0.isNumber || $0 == ":" }) else { return nil }
    let parts = text.split(separator: ":", omittingEmptySubsequences: false).map(String.init)
    guard parts.count == 2 || parts.count == 3 else { return nil }
    let numbers = parts.compactMap(Int.init)
    guard numbers.count == parts.count else { return nil }
    if numbers.count == 2 {
      return numbers[0] * Self.minutesPerHour + numbers[1]
    }
    let seconds =
      numbers[0] * Self.minutesPerHour * Self.secondsPerMinute
      + numbers[1] * Self.secondsPerMinute + numbers[2]
    return Int((Double(seconds) / Double(Self.secondsPerMinute)).rounded())
  }

  private static func amount(_ text: String, marker: String) -> Double {
    guard let range = text.range(of: marker) else { return 0 }
    let digits = text[..<range.lowerBound].reversed().prefix { $0.isNumber || $0 == "." }
    return Double(String(digits.reversed())) ?? 0
  }

  private static func plain(_ text: String) -> Int {
    guard let value = Double(text), value.isFinite else { return 0 }
    return Int(value.rounded())
  }
}
