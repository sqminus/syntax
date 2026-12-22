import Foundation

struct PendingSetLog: Codable, Equatable, Sendable {
  let commandID: UUID
  let exercise: UInt32
  let warmup: Bool
  let recordedAt: Date
  let candidateDigest: String
}

struct WorkoutSuperset: Codable, Equatable, Identifiable {
  var id = UUID()
  var exercises: [UInt32]
  var completedThisRound: Set<UInt32> = []

  mutating func record(_ exercise: UInt32, remaining: Set<UInt32>) -> (next: UInt32?, rest: Bool) {
    // Repeating a movement starts a new round without logging anything for its partner.
    if completedThisRound.contains(exercise) { completedThisRound.removeAll() }
    completedThisRound.insert(exercise)
    let index = exercises.firstIndex(of: exercise) ?? 0
    let cycle = exercises.dropFirst(index + 1) + exercises.prefix(index)
    let next = cycle.first { remaining.contains($0) && !completedThisRound.contains($0) }
    if let next { return (next, false) }
    completedThisRound.removeAll()
    return (exercises.first(where: remaining.contains), true)
  }

  func mapped(using mapping: [UInt32: UInt32]) -> Self? {
    var copy = self
    copy.exercises = exercises.compactMap { mapping[$0] }
    guard copy.exercises.count > 1 else { return nil }
    copy.completedThisRound = Set(completedThisRound.compactMap { mapping[$0] })
    return copy
  }
}

struct WorkoutOrganization: Codable, Equatable {
  var order: [UInt32] = []
  var collapsed: Set<UInt32> = []
  var supersets: [WorkoutSuperset] = []
  var nextRoundExercise: UInt32?

  mutating func reconcile(using mapping: [UInt32: UInt32]) {
    order = order.compactMap { mapping[$0] }
    collapsed = Set(collapsed.compactMap { mapping[$0] })
    nextRoundExercise = nextRoundExercise.flatMap { mapping[$0] }
    supersets = supersets.compactMap { $0.mapped(using: mapping) }
    if let nextRoundExercise, superset(containing: nextRoundExercise) == nil {
      self.nextRoundExercise = nil
    }
  }

  static func grouping(_ exercises: [UInt32], in order: [UInt32]) -> [UInt32] {
    guard let anchor = exercises.first else { return order }
    let partners = Set(exercises.dropFirst())
    let remaining = order.filter { !partners.contains($0) }
    guard let index = remaining.firstIndex(of: anchor) else { return order }
    return Array(remaining[...index]) + exercises.dropFirst() + remaining.dropFirst(index + 1)
  }

  mutating func clearRoundProgress(for exercise: UInt32) {
    if let index = supersets.firstIndex(where: { $0.exercises.contains(exercise) }) {
      supersets[index].completedThisRound.remove(exercise)
    }
  }

  func superset(containing index: UInt32) -> WorkoutSuperset? {
    supersets.first { $0.exercises.contains(index) }
  }
}

extension ActiveWorkoutModel {
  func toggleCollapse(_ index: UInt32) {
    if organization.collapsed.contains(index) {
      organization.collapsed.remove(index)
    } else {
      organization.collapsed.insert(index)
    }
    saveSession()
  }

  func showExercise(_ index: UInt32) {
    if organization.nextRoundExercise == index { organization.nextRoundExercise = nil }
    organization.collapsed.remove(index)
    selectExercise(index)
  }

  func createSuperset(_ exercises: [UInt32]) {
    let order = queuedExercises.map(\.index)
    let entries = Set(order)
    guard exercises.count > 1, Set(exercises).count == exercises.count,
      exercises.allSatisfy({ entries.contains($0) && organization.superset(containing: $0) == nil })
    else { return }
    let previousOrder = queue.order
    queue.order = WorkoutOrganization.grouping(exercises, in: order)
    organization.supersets.append(WorkoutSuperset(exercises: exercises))
    if !isStaged, !saveSession() {
      queue.order = previousOrder
      organization.supersets.removeLast()
    }
  }

  func removeSuperset(containing exercise: UInt32) {
    if let next = organization.nextRoundExercise,
      organization.superset(containing: exercise)?.exercises.contains(next) == true
    {
      organization.nextRoundExercise = nil
    }
    organization.supersets.removeAll { $0.exercises.contains(exercise) }
    saveSession()
  }

  func supersetLabel(for exercise: UInt32) -> String? {
    for (index, group) in organization.supersets.enumerated() {
      if let member = group.exercises.firstIndex(of: exercise) {
        let letter = index < 26 ? String(UnicodeScalar(65 + index) ?? "A") : "\(index + 1)-"
        return "\(letter)\(member + 1)"
      }
    }
    return nil
  }

  func registerRest(after index: UInt32, warmup: Bool, at date: Date, additionalSets: Int = 1) {
    nextSupersetExercise = nil
    if !warmup,
      let group = organization.supersets.firstIndex(where: { $0.exercises.contains(index) })
    {
      let remaining = Set(
        queuedExercises.filter { exercise in
          exercise.sets.count + (exercise.index == index ? additionalSets : 0)
            < targetSetCount(for: exercise)
        }.map(\.index))
      let step = organization.supersets[group].record(index, remaining: remaining)
      nextSupersetExercise = step.next
      if !step.rest {
        session?.clearRest()
        return
      }
    }
    session?.startRest(
      at: date, duration: restSeconds(index, document), exerciseIndex: index)
  }
}
