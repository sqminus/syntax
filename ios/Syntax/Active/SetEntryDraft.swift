import Foundation

struct SetEntryDraft: Equatable {
  enum Kind: Equatable {
    case load
    case distance
  }

  var exerciseIndex: UInt32 = 0
  var kind: Kind = .load
  var weight = ""
  var reps = ""
  var unit: MassUnitSpec = .kg
  var distanceUnit: DistanceUnit = .km
  var bodyweight = false
  var distance = ""
  var duration = ""
  var load = ""
  var rpe = ""
  var warmup = false
  var note = ""
  var changedFields: Set<String>?

  private static let textFields: [String: WritableKeyPath<SetEntryDraft, String>] = [
    "weight": \.weight, "reps": \.reps, "distance": \.distance, "duration": \.duration,
    "load": \.load, "rpe": \.rpe, "note": \.note,
  ]

  mutating func trackChanges(from previous: Self, existing: Self?) {
    guard existing == nil || existing?.changedFields != nil else { return }
    var fields = existing?.changedFields ?? []
    for (name, path) in Self.textFields where self[keyPath: path] != previous[keyPath: path] {
      fields.insert(name)
    }
    if weight != previous.weight || unit != previous.unit { fields.insert("unit") }
    if distanceUnit != previous.distanceUnit { fields.insert("distanceUnit") }
    if bodyweight != previous.bodyweight { fields.insert("bodyweight") }
    if kind != previous.kind { fields.insert("kind") }
    if warmup != previous.warmup { fields.insert("warmup") }
    changedFields = fields
  }

  func applied(to base: Self) -> Self {
    guard let changedFields else { return self }
    var result = base
    for (name, path) in Self.textFields where changedFields.contains(name) {
      result[keyPath: path] = self[keyPath: path]
    }
    if changedFields.contains("unit") { result.unit = unit }
    if changedFields.contains("distanceUnit") { result.distanceUnit = distanceUnit }
    if changedFields.contains("bodyweight") { result.bodyweight = bodyweight }
    if changedFields.contains("kind") { result.kind = kind }
    if changedFields.contains("warmup") { result.warmup = warmup }
    return result
  }

  static func from(set: SetRecord, exerciseIndex: UInt32) -> SetEntryDraft {
    var draft = SetEntryDraft()
    draft.exerciseIndex = exerciseIndex
    draft.warmup = set.warmup
    draft.note = set.note ?? ""
    if let rpe = set.rpe {
      draft.rpe = display(rpe)
    }
    switch set.body {
    case .load(let weight, let unit, _, let reps):
      draft.kind = .load
      draft.reps = String(reps)
      switch unit {
      case .kg:
        draft.unit = .kg
        draft.weight = weight.map(display) ?? ""
      case .lbs:
        draft.unit = .lbs
        draft.weight = weight.map(display) ?? ""
      case .bodyweight:
        draft.bodyweight = true
      }
    case .distance(let distance):
      draft.kind = .distance
      draft.distance = distance
      if let parsed = DistanceUnit.parsed(from: distance) {
        draft.distanceUnit = parsed
      }
    case .timed(let duration):
      draft.kind = .distance
      draft.duration = duration
    case .cardio(let distance, let duration, let load):
      draft.kind = .distance
      draft.distance = distance
      if let parsed = DistanceUnit.parsed(from: distance) {
        draft.distanceUnit = parsed
      }
      if let load {
        draft.load = display(load.weight)
        draft.unit = load.unit == .kg ? .kg : .lbs
        draft.duration = duration == "0:00" ? "" : duration
      } else {
        draft.duration = duration
      }
    case .labeled:
      draft.kind = .load
    }
    return draft
  }

  func preparedForEntry(cardio: Bool, timed: Bool, loadedDistance: Bool = false) -> Self {
    var value = self
    if loadedDistance || cardio {
      value.kind = .distance
    } else if timed {
      value.kind = .distance
      value.distance = ""
      value.load = ""
    } else {
      value.kind = .load
    }
    return value
  }

  func spec() -> SetSpec? {
    let rpeValue: Double?
    if rpe.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
      rpeValue = nil
    } else if let parsed = Self.decimal(rpe) {
      rpeValue = parsed
    } else {
      return nil
    }
    switch kind {
    case .load:
      return loadSpec(noteValue: Self.trimmed(note), rpeValue: rpeValue)
    case .distance:
      return distanceSpec(noteValue: Self.trimmed(note), rpeValue: rpeValue)
    }
  }

  private func loadSpec(noteValue: String?, rpeValue: Double?) -> SetSpec? {
    guard let repsValue = Self.whole(reps) else { return nil }
    let weightValue: Double?
    if bodyweight {
      weightValue = nil
    } else {
      guard let parsed = Self.decimal(weight) else { return nil }
      weightValue = parsed
    }
    return SetSpec(
      weight: weightValue,
      unit: bodyweight ? nil : unit,
      bodyweight: bodyweight,
      reps: repsValue,
      rpe: rpeValue,
      warmup: warmup,
      note: noteValue,
      duration: nil,
      distance: nil
    )
  }

  private func distanceSpec(noteValue: String?, rpeValue: Double?) -> SetSpec? {
    let distanceValue = Self.trimmed(distance).map {
      Self.withDefaultDistanceUnit($0, unit: distanceUnit)
    }
    var durationValue = Self.trimmed(duration).map(Self.normalizeDuration)
    guard distanceValue != nil || durationValue != nil else { return nil }
    let loadValue: Double?
    if load.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
      loadValue = nil
    } else if distanceValue != nil, let parsed = Self.decimal(load) {
      loadValue = parsed
    } else {
      return nil
    }
    // The workout format stores load on cardio lines (`50m × 0:00 @152kg`), so supply `0:00`
    // when the lifter records weight + distance without a split time.
    if loadValue != nil, durationValue == nil {
      durationValue = "0:00"
    }
    return SetSpec(
      weight: loadValue,
      unit: loadValue == nil ? nil : unit,
      bodyweight: false,
      reps: nil,
      rpe: rpeValue,
      warmup: warmup,
      note: noteValue,
      duration: durationValue,
      distance: distanceValue
    )
  }

  // The DIST column is labelled with the active distance unit, so a bare number
  // would otherwise be an unwritable line.
  static func withDefaultDistanceUnit(_ text: String, unit: DistanceUnit = .km) -> String {
    let normalized = normalizeLeadingDecimal(text)
    return decimal(normalized) == nil ? normalized : normalized + unit.rawValue
  }

  static func normalizeLeadingDecimal(_ text: String) -> String {
    guard text.hasPrefix("."), text.count >= 2 else { return text }
    let second = text[text.index(after: text.startIndex)]
    return second.isASCII && second.isNumber ? "0" + text : text
  }

  static func normalizeDuration(_ text: String) -> String {
    let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !value.isEmpty, !value.contains(where: \.isWhitespace) else { return value }
    if value.contains("."), !value.contains(":") {
      let candidate = value.replacingOccurrences(of: ".", with: ":")
      if FocusLoggedLine.isDuration(candidate) {
        return candidate
      }
    }
    if value.allSatisfy({ $0.isASCII && $0.isNumber }) {
      return value + "s"
    }
    return value
  }

  static func display(_ value: Double) -> String {
    if value.isFinite, abs(value) < Double(Int.max / 2), value == value.rounded() {
      return String(Int(value))
    }
    return String(value)
  }

  private static func trimmed(_ text: String) -> String? {
    let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
    return value.isEmpty ? nil : value
  }

  private static func decimal(_ text: String) -> Double? {
    let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !value.isEmpty else { return nil }
    return Double(value)
  }

  private static func whole(_ text: String) -> UInt32? {
    let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !value.isEmpty else { return nil }
    return UInt32(value)
  }
}

// Same line `format_set` writes: canonical distance, a `×`, and a duration token.
// `2 km` becomes `2km` so the parser reads the line back as distance × time.
enum FocusLoggedLine {
  static func markdown(for draft: SetEntryDraft) -> String? {
    guard let spec = draft.spec() else { return nil }
    return markdown(for: spec)
  }

  static func markdown(for spec: SetSpec) -> String? {
    guard valid(spec.note), let measure = measure(spec) else { return nil }
    var parts = [measure]
    if let rpe = spec.rpe { parts.append("@RPE\(SetEntryDraft.display(rpe))") }
    if spec.warmup { parts.append("*warmup*") }
    if let note = spec.note { parts.append("\"\(note)\"") }
    return parts.joined(separator: " ")
  }

  static func canonicalDistance(_ raw: String) -> String? {
    let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    guard let split = leadingNumber(text), split.value.isFinite, split.value >= 0 else {
      return nil
    }
    guard let unit = distanceUnit(split.rest) else { return nil }
    return SetEntryDraft.display(split.value) + unit
  }

  static func isDuration(_ token: String) -> Bool {
    if token.isEmpty || token.contains(where: \.isWhitespace) { return false }
    let parts = token.split(separator: ":", omittingEmptySubsequences: false).map(String.init)
    switch parts.count {
    case 1: return isU32Suffix(parts[0])
    case 2: return isU32(parts[0]) && isMMSuffix(parts[1])
    case 3: return isU32(parts[0]) && isMM(parts[1]) && isMM(parts[2])
    default: return false
    }
  }

  private static func measure(_ spec: SetSpec) -> String? {
    if spec.bodyweight {
      guard let reps = spec.reps else { return nil }
      return "BW × \(reps)"
    }
    if let distance = text(spec.distance), let duration = text(spec.duration) {
      return cardio(distance, duration, spec)
    }
    if let weight = spec.weight, let unit = spec.unit, let reps = spec.reps {
      return "\(SetEntryDraft.display(weight))\(unitName(unit)) × \(reps)"
    }
    if let distance = text(spec.distance) { return canonicalDistance(distance) }
    guard let duration = text(spec.duration) else { return nil }
    // `60m` is a duration token and also meters, so a timed line would not read back.
    guard canonicalDistance(duration) == nil, isDuration(duration) else { return nil }
    return duration
  }

  private static func cardio(_ distance: String, _ duration: String, _ spec: SetSpec) -> String? {
    guard let distance = canonicalDistance(distance), isDuration(duration) else { return nil }
    guard let weight = spec.weight, let unit = spec.unit else {
      return "\(distance) × \(duration)"
    }
    let load = SetEntryDraft.display(weight) + unitName(unit)
    return "\(distance) × \(duration) @\(load)"
  }

  private static func text(_ value: String?) -> String? {
    guard let value else { return nil }
    let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
    return trimmed.isEmpty ? nil : trimmed
  }

  private static func valid(_ note: String?) -> Bool {
    guard let note else { return true }
    return !note.isEmpty && !note.contains("\"") && !note.contains("\n") && !note.contains("\r")
  }

  private static func unitName(_ unit: MassUnitSpec) -> String {
    unit == .lbs ? "lbs" : "kg"
  }

  private static func distanceUnit(_ rest: String) -> String? {
    switch rest.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
    case "km": "km"
    case "mi", "mile", "miles": "mi"
    case "m", "meter", "meters": "m"
    default: nil
    }
  }

  private static func leadingNumber(_ text: String) -> (value: Double, rest: String)? {
    let characters = Array(SetEntryDraft.normalizeLeadingDecimal(text))
    guard let first = characters.first, first.isASCII, first.isNumber else { return nil }
    var end = 0
    while end < characters.count, characters[end].isASCII, characters[end].isNumber { end += 1 }
    if end < characters.count, characters[end] == "." {
      var cursor = end + 1
      while cursor < characters.count, characters[cursor].isASCII, characters[cursor].isNumber {
        cursor += 1
      }
      if cursor > end + 1 { end = cursor }
    }
    guard let value = Double(String(characters[..<end])) else { return nil }
    return (value, String(characters[end...]))
  }

  private static func isU32(_ token: String) -> Bool {
    !token.isEmpty && token.allSatisfy { $0.isASCII && $0.isNumber }
  }

  private static func isMM(_ token: String) -> Bool {
    token.count == 2 && isU32(token)
  }

  private static func isMMSuffix(_ token: String) -> Bool {
    if isMM(token) { return true }
    let bytes = Array(token.utf8)
    guard bytes.count == 3, isMM(String(token.prefix(2))) else { return false }
    return bytes[2] == UInt8(ascii: "s") || bytes[2] == UInt8(ascii: "m")
  }

  private static func isU32Suffix(_ token: String) -> Bool {
    guard let last = token.utf8.last else { return false }
    if token.count > 1, last == UInt8(ascii: "s") || last == UInt8(ascii: "m") {
      return isU32(String(token.dropLast()))
    }
    return isU32(token)
  }
}
