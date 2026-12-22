import Foundation

enum HistoryCopy {
  static let screenTitle = String(localized: "History")
  static let retry = String(localized: "Try again")
  static let empty = String(localized: "No workouts in this vault.")
  static let readOnly = String(localized: "Read-only")
  static let noDate = String(localized: "No date")
  static let hybrid = String(localized: "Hybrid")
  static let unreadable = String(localized: "This workout could not be read.")

  static func exerciseCount(_ count: Int) -> String {
    if count == 1 {
      return String(localized: "1 exercise")
    }
    return String(localized: "\(count) exercises")
  }
}

/// App-side wrapper around the SDK value API.
///
/// The SDK returns an owned `DocumentView` and does not touch the vault.
/// History reads markdown text here and keeps path decisions in the reader.
enum WorkoutDocuments {
  static func parse(_ markdown: String) throws -> DocumentView {
    try parseDocument(markdown: markdown)
  }
}

enum HistoryDocument: Equatable, Sendable {
  case parsed(DocumentView)
  case unreadable
}

struct HistoryWorkout: Equatable, Sendable, Identifiable {
  let fileName: String
  let document: HistoryDocument
  let headingDate: String?

  init(fileName: String, document: HistoryDocument) {
    self.fileName = fileName
    self.document = document
    let parsed: DocumentView?
    if case .parsed(let value) = document { parsed = value } else { parsed = nil }
    headingDate = HistoryDateText.resolve(
      heading: parsed?.heading?.date,
      metadata: parsed?.metadata.first { $0.key.caseInsensitiveCompare("date") == .orderedSame }?
        .value,
      title: parsed?.heading?.title, fileName: fileName)
  }

  var id: String { fileName }

  var parsed: DocumentView? {
    if case .parsed(let document) = document {
      return document
    }
    return nil
  }

  var status: String? {
    parsed?.metadata.first { $0.key.caseInsensitiveCompare("status") == .orderedSame }?
      .value.lowercased()
  }

  var title: String {
    if let title = parsed?.heading?.title, !title.isEmpty {
      return title
    }
    return Self.stem(fileName)
  }

  var exerciseCount: Int {
    parsed?.exercises.count ?? 0
  }

  var isHybrid: Bool {
    guard let parsed else { return false }
    return parsed.metadata.contains { entry in
      entry.key.caseInsensitiveCompare("type") == .orderedSame
        && entry.value.caseInsensitiveCompare("hybrid") == .orderedSame
    }
  }

  var isReadOnly: Bool {
    guard let parsed else { return true }
    return parsed.editability == .readOnly
  }

  static func stem(_ fileName: String) -> String {
    let suffix = ".workout.md"
    if fileName.hasSuffix(suffix) {
      return String(fileName.dropLast(suffix.count))
    }
    return fileName
  }
}

struct HistoryRow: Equatable, Identifiable, Sendable {
  let fileName: String
  let title: String
  let date: String?
  let subtitle: String

  var id: String { fileName }
}

struct HistorySegment: Equatable {
  let name: String
  let distance: String
  let time: String?
  let pace: String?
  let load: String?
}

enum HistorySetDetail: Equatable {
  case line(String)
  case segment(distance: String, time: String?, pace: String?, load: String?)
}

struct HistoryExerciseDetail: Equatable, Identifiable {
  let id: Int
  let name: String
  let sets: [HistorySetDetail]
  let summary: WorkoutSetSummary
}

struct HistoryNotice: Equatable {
  let wording: String
  let message: String
}

enum HistoryNoticeWording {
  /// Plain label for one SDK diagnostic. Unknown construct ids still appear.
  static func wording(construct: String) -> String {
    switch construct {
    case "fenced-streams":
      "Streams block not shown"
    case "fenced-laps":
      "Laps block not shown"
    case "other-fence":
      "Fenced block not shown"
    case "unclosed-fence":
      "Unclosed block not shown"
    case "unparsed-set":
      "Unrecognised set"
    case "unattached-list":
      "List item not shown"
    case "extra-heading":
      "Extra heading not shown"
    case "unknown-line":
      "Line not shown"
    case "mixed-newlines":
      "Mixed line endings, read-only"
    default:
      "Unsupported \(construct)"
    }
  }
}

struct HistoryDetail: Equatable {
  let fileName: String
  let title: String
  let date: String?
  let isHybrid: Bool
  let isReadOnly: Bool
  let isUnreadable: Bool
  let exercises: [HistoryExerciseDetail]
  let notices: [HistoryNotice]
  var summary = HistoryDetailSummary()
  var sessionNote: String?
  var shareExercises: [ExerciseRecord]? = nil

  var segments: [HistorySegment] {
    exercises.flatMap { exercise in
      exercise.sets.compactMap { set in
        guard case .segment(let distance, let time, let pace, let load) = set else {
          return nil
        }
        return HistorySegment(
          name: exercise.name,
          distance: distance,
          time: time,
          pace: pace,
          load: load
        )
      }
    }
  }
}

enum HistoryListModel {
  /// Newest heading date first. A missing heading date sorts after every dated
  /// workout. The filename is only a tie-break; it is not read as a date.
  static func rows(from workouts: [HistoryWorkout]) -> [HistoryRow] {
    ordered(workouts).map(row)
  }

  static func ordered(_ workouts: [HistoryWorkout]) -> [HistoryWorkout] {
    workouts.sorted(by: isNewer)
  }

  static func isNewer(_ lhs: HistoryWorkout, _ rhs: HistoryWorkout) -> Bool {
    switch (lhs.headingDate, rhs.headingDate) {
    case (let left?, let right?) where left != right:
      return left > right
    case (_?, nil):
      return true
    case (nil, _?):
      return false
    default:
      return lhs.fileName > rhs.fileName
    }
  }

  static func row(_ workout: HistoryWorkout) -> HistoryRow {
    HistoryRow(
      fileName: workout.fileName,
      title: workout.title,
      date: workout.headingDate,
      subtitle: subtitle(for: workout)
    )
  }

  static func subtitle(for workout: HistoryWorkout) -> String {
    var parts = [workout.headingDate ?? HistoryCopy.noDate]
    if workout.isHybrid {
      parts.append(HistoryCopy.hybrid)
    } else {
      parts.append(HistoryCopy.exerciseCount(workout.exerciseCount))
    }
    if workout.isReadOnly {
      parts.append(HistoryCopy.readOnly)
    }
    return parts.joined(separator: " · ")
  }
}

enum HistoryDetailModel {
  static func make(_ workout: HistoryWorkout) -> HistoryDetail {
    HistoryDetail(
      fileName: workout.fileName,
      title: workout.title,
      date: workout.headingDate,
      isHybrid: workout.isHybrid,
      isReadOnly: workout.isReadOnly,
      isUnreadable: workout.parsed == nil,
      exercises: exerciseDetails(in: workout),
      notices: notices(in: workout),
      summary: HistoryDetailSummary.make(workout),
      sessionNote: workout.parsed?.sessionNote,
      shareExercises: workout.parsed?.exercises
    )
  }

  private static func exerciseDetails(in workout: HistoryWorkout) -> [HistoryExerciseDetail] {
    guard let exercises = workout.parsed?.exercises else { return [] }
    var details: [HistoryExerciseDetail] = []
    for (index, exercise) in exercises.enumerated() {
      details.append(
        HistoryExerciseDetail(
          id: index,
          name: exercise.name,
          sets: exercise.sets.map(setDetail),
          summary: WorkoutSetSummary(exercise.sets)
        )
      )
    }
    return details
  }

  private static func notices(in workout: HistoryWorkout) -> [HistoryNotice] {
    guard let diagnostics = workout.parsed?.diagnostics else { return [] }
    var notices: [HistoryNotice] = []
    for diagnostic in diagnostics {
      notices.append(
        HistoryNotice(
          wording: HistoryNoticeWording.wording(construct: diagnostic.construct),
          message: diagnostic.message
        )
      )
    }
    return notices
  }

  private static func setDetail(_ set: SetRecord) -> HistorySetDetail {
    if case .cardio(let distance, let duration, let load) = set.body {
      let time = load != nil && duration == "0:00" ? nil : duration
      let pace = time.map { HistoryPace.pace(distance: distance, duration: $0) ?? "—" }
      return .segment(
        distance: distance,
        time: time,
        pace: pace,
        load: load.map(loadText)
      )
    }
    return .line(line(for: set))
  }

  private static func line(for set: SetRecord) -> String {
    var parts = [bodyText(set.body)]
    if set.warmup {
      parts.append("Warmup")
    }
    if let rpe = set.rpe {
      parts.append("RPE \(WeightText.format(rpe))")
    }
    if let note = set.note, !note.isEmpty {
      parts.append(note)
    }
    return parts.joined(separator: " · ")
  }

  private static func bodyText(_ body: SetBodyView) -> String {
    switch body {
    case .load(let weight, let unit, _, let reps):
      return "\(loadLabel(weight: weight, unit: unit)) × \(reps)"
    case .timed(let duration):
      return duration
    case .distance(let distance):
      return distance
    case .cardio(let distance, let duration, let load):
      var text = "\(distance) × \(duration)"
      if let load {
        text += " @\(loadText(load))"
      }
      return text
    case .labeled(let label, let value):
      return "\(labelText(label)) \(value)"
    }
  }

  private static func loadLabel(weight: Double?, unit: SetUnitView) -> String {
    switch unit {
    case .bodyweight:
      return "BW"
    case .kg:
      return mass(weight, unit: "kg")
    case .lbs:
      return mass(weight, unit: "lbs")
    }
  }

  private static func mass(_ weight: Double?, unit: String) -> String {
    guard let weight else { return unit }
    return "\(WeightText.format(weight))\(unit)"
  }

  private static func loadText(_ load: CardioLoadView) -> String {
    let unit = load.unit == .kg ? "kg" : "lbs"
    return "\(WeightText.format(load.weight))\(unit)"
  }

  private static func labelText(_ label: SetLabelView) -> String {
    switch label {
    case .distance:
      "Distance"
    case .pace:
      "Pace"
    case .target:
      "Target"
    case .time:
      "Time"
    case .duration:
      "Duration"
    }
  }
}
