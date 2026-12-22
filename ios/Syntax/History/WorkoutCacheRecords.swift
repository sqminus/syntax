import Foundation

/// Codable mirror of the SDK `DocumentView`, so cached workouts survive a relaunch.
struct CachedDocument: Codable, Equatable {
  let formatted: String
  let readOnly: Bool
  let diagnostics: [CachedDiagnostic]
  let heading: CachedHeading?
  let metadata: [CachedMetadata]
  let exercises: [CachedExercise]

  init(_ view: DocumentView) {
    formatted = view.formatted
    switch view.editability {
    case .editable: readOnly = false
    case .readOnly: readOnly = true
    }
    diagnostics = view.diagnostics.map(CachedDiagnostic.init)
    heading = view.heading.map(CachedHeading.init)
    metadata = view.metadata.map(CachedMetadata.init)
    exercises = view.exercises.map(CachedExercise.init)
  }

  var value: DocumentView {
    DocumentView(
      formatted: formatted, editability: readOnly ? .readOnly : .editable,
      diagnostics: diagnostics.map(\.value), heading: heading?.value,
      metadata: metadata.map(\.record), exercises: exercises.map(\.value))
  }
}

struct CachedDiagnostic: Codable, Equatable {
  let line: UInt32
  let construct: String
  let message: String

  init(_ record: DiagnosticRecord) {
    line = record.line
    construct = record.construct
    message = record.message
  }

  var value: DiagnosticRecord {
    DiagnosticRecord(line: line, construct: construct, message: message)
  }
}

struct CachedHeading: Codable, Equatable {
  let date: String?
  let title: String

  init(_ heading: HeadingView) {
    date = heading.date
    title = heading.title
  }

  var value: HeadingView { HeadingView(date: date, title: title) }
}

struct CachedMetadata: Codable, Equatable {
  let key: String
  let value: String

  init(_ record: MetadataRecord) {
    key = record.key
    value = record.value
  }

  var record: MetadataRecord { MetadataRecord(key: key, value: value) }
}

struct CachedExercise: Codable, Equatable {
  let index: UInt32
  let level: UInt8
  let rawHeading: String
  let name: String
  let sets: [CachedSet]

  init(_ record: ExerciseRecord) {
    index = record.index
    level = record.level
    rawHeading = record.rawHeading
    name = record.name
    sets = record.sets.map(CachedSet.init)
  }

  var value: ExerciseRecord {
    ExerciseRecord(
      index: index, level: level, rawHeading: rawHeading, name: name, sets: sets.map(\.value))
  }
}

struct CachedSet: Codable, Equatable {
  let index: UInt32
  let raw: String
  let warmup: Bool
  let note: String?
  let rpe: Double?
  let body: CachedSetBody

  init(_ record: SetRecord) {
    index = record.index
    raw = record.raw
    warmup = record.warmup
    note = record.note
    rpe = record.rpe
    body = CachedSetBody(record.body)
  }

  var value: SetRecord {
    SetRecord(index: index, raw: raw, warmup: warmup, note: note, rpe: rpe, body: body.value)
  }
}

enum CachedSetBody: Codable, Equatable {
  case load(weight: Double?, unit: CachedSetUnit, unitExplicit: Bool, reps: UInt32)
  case timed(duration: String)
  case distance(distance: String)
  case cardio(distance: String, duration: String, load: CachedCardioLoad?)
  case labeled(label: CachedSetLabel, value: String)

  init(_ body: SetBodyView) {
    switch body {
    case .load(let weight, let unit, let unitExplicit, let reps):
      self = .load(
        weight: weight, unit: CachedSetUnit(unit), unitExplicit: unitExplicit, reps: reps)
    case .timed(let duration):
      self = .timed(duration: duration)
    case .distance(let distance):
      self = .distance(distance: distance)
    case .cardio(let distance, let duration, let load):
      self = .cardio(distance: distance, duration: duration, load: load.map(CachedCardioLoad.init))
    case .labeled(let label, let value):
      self = .labeled(label: CachedSetLabel(label), value: value)
    }
  }

  var value: SetBodyView {
    switch self {
    case .load(let weight, let unit, let unitExplicit, let reps):
      return .load(weight: weight, unit: unit.value, unitExplicit: unitExplicit, reps: reps)
    case .timed(let duration):
      return .timed(duration: duration)
    case .distance(let distance):
      return .distance(distance: distance)
    case .cardio(let distance, let duration, let load):
      return .cardio(distance: distance, duration: duration, load: load?.value)
    case .labeled(let label, let value):
      return .labeled(label: label.value, value: value)
    }
  }
}

struct CachedCardioLoad: Codable, Equatable {
  let weight: Double
  let lbs: Bool

  init(_ load: CardioLoadView) {
    weight = load.weight
    switch load.unit {
    case .kg: lbs = false
    case .lbs: lbs = true
    }
  }

  var value: CardioLoadView { CardioLoadView(weight: weight, unit: lbs ? .lbs : .kg) }
}

enum CachedSetUnit: String, Codable {
  case kg, lbs, bodyweight

  init(_ unit: SetUnitView) {
    switch unit {
    case .kg: self = .kg
    case .lbs: self = .lbs
    case .bodyweight: self = .bodyweight
    }
  }

  var value: SetUnitView {
    switch self {
    case .kg: .kg
    case .lbs: .lbs
    case .bodyweight: .bodyweight
    }
  }
}

enum CachedSetLabel: String, Codable {
  case distance, pace, target, time, duration

  init(_ label: SetLabelView) {
    switch label {
    case .distance: self = .distance
    case .pace: self = .pace
    case .target: self = .target
    case .time: self = .time
    case .duration: self = .duration
    }
  }

  var value: SetLabelView {
    switch self {
    case .distance: .distance
    case .pace: .pace
    case .target: .target
    case .time: .time
    case .duration: .duration
    }
  }
}
