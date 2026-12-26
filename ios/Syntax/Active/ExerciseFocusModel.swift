import Foundation
import Observation

enum FocusRowState: Equatable {
  case completed
  case current
  case notStarted
}

enum FocusRowStyle: Equatable {
  case completed
  case current
  case pending
  case pendingHighContrast
}

enum FocusField: Hashable {
  case weight(Int)
  case reps(Int)
  case load(Int)
  case duration(Int)
  case distance(Int)
}

@MainActor
@Observable
final class ExerciseFocusModel {
  var exercise: ExerciseRecord
  var defaults: SetDefaults
  var overlays: [Int: SetEntryDraft]
  var editingIndex: Int?
  var armedDeleteIndex: Int?
  var pendingDeletion: PendingSetDeletion?
  var noteTarget: FocusSetSlot?
  var occurrence: Int
  var send: @MainActor (WorkoutCommand) async -> Bool
  var onChange: @MainActor () -> Void

  init(
    exercise: ExerciseRecord,
    defaults: SetDefaults = SetDefaults(),
    occurrence: Int = 1,
    targetSetCount: Int? = nil,
    overlays: [Int: SetEntryDraft] = [:],
    previousSessionSet: SetRecord? = nil,
    send: @escaping @MainActor (WorkoutCommand) async -> Bool = { _ in false },
    onChange: @escaping @MainActor () -> Void = {}
  ) {
    self.exercise = exercise
    self.occurrence = occurrence
    self.defaults = Self.seeded(
      defaults, exercise: exercise, targetSetCount: targetSetCount,
      previousSessionSet: previousSessionSet)
    self.overlays = overlays
    self.send = send
    self.onChange = onChange
  }

  var targetSetCount: Int {
    FocusExerciseKind.targetSetCount(for: exercise, defaults: defaults)
  }

  var rowCount: Int { max(targetSetCount, exercise.sets.count) }

  var hasSets: Bool { !exercise.sets.isEmpty }

  func previousWorkingSet(at row: Int) -> SetRecord? {
    ExerciseHistoryLookup.previousWorkingSet(
      at: row, in: exercise,
      previousSets: defaults.previousWorkingSets(for: exercise, occurrence: occurrence),
      warmupAt: isWarmupDraft)
  }

  /// The 1-based set number shown on the row badge, skipping warmups before it.
  func workingSetNumber(at row: Int) -> Int {
    ExerciseHistoryLookup.workingSetNumber(at: row, in: exercise, warmupAt: isWarmupDraft)
  }

  /// An unlogged row's warmup flag lives in its overlay, since `UpcomingSetValues`
  /// never inherits warmup from the active row.
  private func isWarmupDraft(at row: Int) -> Bool {
    overlays[row]?.warmup ?? false
  }

  func state(at index: Int) -> FocusRowState {
    if index < exercise.sets.count { return .completed }
    if index == exercise.sets.count { return .current }
    return .notStarted
  }

  func style(at index: Int, highContrast: Bool) -> FocusRowStyle {
    switch state(at: index) {
    case .completed: .completed
    case .current: .current
    case .notStarted: highContrast ? .pendingHighContrast : .pending
    }
  }

  func draft(at index: Int) -> SetEntryDraft {
    let stored = storedDraft(at: index)
    let activeIndex = (exercise.sets.count..<rowCount).first { !isWarmupDraft(at: $0) }
    let upcoming =
      state(at: index) == .notStarted
      && !isWarmupDraft(at: index)
      && (activeIndex.map { index > $0 } ?? false)
    let active = activeIndex.map { typedDraft(at: $0) } ?? typedActiveDraft()
    return UpcomingSetValues.draft(
      upcoming: upcoming && !active.warmup,
      ownEdit: overlays[index],
      active: active,
      stored: stored
    )
  }

  func addSet() {
    defaults.addTargetSet(for: exercise.index)
    onChange()
  }

  private func typedActiveDraft() -> SetEntryDraft {
    typedDraft(at: exercise.sets.count)
  }

  private func typedDraft(at index: Int) -> SetEntryDraft {
    let stored = storedDraft(at: index)
    return overlays[index]?.applied(to: stored) ?? stored
  }

  private func storedDraft(at index: Int) -> SetEntryDraft {
    if let logged = exercise.sets.focusElement(at: index) {
      return SetEntryDraft.from(set: logged, exerciseIndex: exercise.index)
    }
    return prefilledDraft(at: index)
  }

  private func prefilledDraft(at index: Int) -> SetEntryDraft {
    defaults.entryDraft(for: exercise, occurrence: occurrence, at: index, warmupAt: isWarmupDraft)
  }

  private static func seeded(
    _ defaults: SetDefaults,
    exercise: ExerciseRecord,
    targetSetCount: Int?,
    previousSessionSet: SetRecord?
  ) -> SetDefaults {
    var stored = defaults
    if let targetSetCount {
      stored.targetSetCounts[exercise.index] = targetSetCount
    }
    guard let previousSessionSet, stored.workoutsNewestFirst.isEmpty else { return stored }
    var prior = exercise
    prior.sets = [previousSessionSet]
    stored.workoutsNewestFirst = [[prior]]
    return stored
  }
}

extension Array {
  func focusElement(at index: Int) -> Element? {
    indices.contains(index) ? self[index] : nil
  }
}
