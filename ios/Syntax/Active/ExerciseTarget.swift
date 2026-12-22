import Foundation

struct ExerciseTarget: Equatable {
  let text: String
  let prescription: SetPrescription?

  init(_ text: String) {
    self.text = text
    prescription = SetPrescription(text)
  }
}

struct SetPrescription: Equatable {
  enum Load: Equatable {
    case bodyweight
    case weight(Double, MassUnitSpec)
  }

  struct Mass: Equatable {
    let value: Double
    let unit: MassUnitSpec
  }

  enum Measure: Equatable {
    case repetitions(UInt32, Load?)
    case distance(Double, DistanceUnit, Mass?)
    case duration(seconds: Int)
  }

  let setCount: Int
  let measure: Measure

  init?(_ text: String) {
    let text = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    if let (count, measure) = Self.distanceOrDuration(text) ?? Self.repetitions(text) {
      setCount = count
      self.measure = measure
    } else {
      return nil
    }
  }

  private static func repetitions(_ text: String) -> (Int, Measure)? {
    let pattern =
      #/([0-9]+)\s*[x×]\s*([0-9]+)(?:\s*[-–]\s*([0-9]+))?(?:\s*@\s*(?:(bw)|([0-9]+(?:\.[0-9]+)?)\s*(kg|lbs?)))?(?:(?:\s+|[,;·|]).*)?/#
    guard
      let (_, count, minimum, maximum, bodyweight, weight, unit) =
        text.wholeMatch(of: pattern)?.output,
      let setCount = Int(count), setCount > 0,
      let reps = UInt32(minimum), reps > 0
    else { return nil }
    if let maximum {
      guard let upper = UInt32(maximum), upper >= reps else { return nil }
    }
    let load: Load?
    if bodyweight != nil {
      load = .bodyweight
    } else if let weight, let unit {
      guard let mass = mass(weight, unit: unit) else { return nil }
      load = .weight(mass.value, mass.unit)
    } else {
      load = nil
    }
    return (setCount, .repetitions(reps, load))
  }

  private static func distanceOrDuration(_ text: String) -> (Int, Measure)? {
    let prefix = #/(?:(\d+)\s*[x×]\s*|r[1-9][0-9]*:\s*)/#
    guard let prefixMatch = text.prefixMatch(of: prefix) else { return nil }
    let (_, repetitions) = prefixMatch.output
    let count = repetitions.flatMap { Int($0) } ?? (repetitions == nil ? 1 : 0)
    guard count > 0 else { return nil }
    let value = text[prefixMatch.range.upperBound...]
    let distance =
      #/([0-9]+(?:\.[0-9]+)?)\s*(km|mi|m)(?:\s*@\s*([0-9]+(?:\.[0-9]+)?)\s*(kg|lbs?)\b)?(?:(?:\s+|[,;·|@]).*)?/#
    if let (_, amount, unit, weight, weightUnit) = value.wholeMatch(of: distance)?.output,
      let amount = Double(amount), amount > 0, amount < Double(Int.max),
      let unit = DistanceUnit(rawValue: String(unit))
    {
      if let weight, let weightUnit {
        guard let mass = mass(weight, unit: weightUnit) else { return nil }
        return (count, .distance(amount, unit, mass))
      }
      return (count, .distance(amount, unit, nil))
    }
    let duration = #/([0-9]+s|[0-9]+:[0-9]{2}(?::[0-9]{2})?)(?:(?:\s+|[,;·|@]).*)?/#
    guard let (_, duration) = value.wholeMatch(of: duration)?.output,
      let seconds = GymTimeFormatter.totalSeconds(from: String(duration)), seconds > 0
    else { return nil }
    return (count, .duration(seconds: seconds))
  }

  private static func mass(_ text: Substring, unit: Substring) -> Mass? {
    guard let value = Double(text), value.isFinite, value < Double(Int.max) else { return nil }
    return Mass(value: value, unit: unit == "kg" ? .kg : .lbs)
  }

  var loggingMode: ExerciseLoggingMode? {
    switch measure {
    case .repetitions: nil
    case .distance(_, _, let mass): mass == nil ? .distTime : .loadDist
    case .duration: .timed
    }
  }

  var distanceUnit: DistanceUnit? {
    if case .distance(_, let unit, _) = measure { return unit }
    return nil
  }

  func values(using fallback: ExerciseDefaults) -> ExerciseDefaults {
    guard case .repetitions(let reps, let load) = measure else { return fallback }
    return switch load {
    case .bodyweight:
      ExerciseDefaults(weight: nil, reps: reps, bodyweight: true)
    case .weight(let weight, let unit):
      ExerciseDefaults(weight: weight, reps: reps, unit: unit)
    case nil:
      ExerciseDefaults(
        weight: fallback.weight, reps: reps, unit: fallback.unit, bodyweight: fallback.bodyweight)
    }
  }

  func prefill(_ draft: inout SetEntryDraft, distanceUnit: DistanceUnit?) {
    switch measure {
    case .repetitions(let reps, let load):
      draft.reps = String(reps)
      switch load {
      case .bodyweight:
        draft.bodyweight = true
        draft.weight = ""
      case .weight(let weight, let unit):
        draft.bodyweight = false
        draft.weight = SetEntryDraft.display(weight)
        draft.unit = unit
      case nil: break
      }
    case .distance(let amount, let unit, let mass):
      draft.kind = .distance
      draft.distanceUnit = distanceUnit ?? unit
      draft.distance = unit.display(amount, in: draft.distanceUnit)
      draft.duration = ""
      draft.load = mass.map { SetEntryDraft.display($0.value) } ?? ""
      if let mass {
        draft.unit = mass.unit
      }
    case .duration(let seconds):
      draft.kind = .distance
      draft.duration = GymTimeFormatter.formatSeconds(seconds)
    }
  }
}
