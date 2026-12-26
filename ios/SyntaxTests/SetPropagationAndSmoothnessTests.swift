import Combine
import XCTest
import os

@testable import Syntax

@MainActor
final class SetPropagationAndSmoothnessTests: XCTestCase {
  private func makeExercise(name: String = "Bench Press", sets: [SetRecord] = []) -> ExerciseRecord
  {
    ExerciseRecord(index: 0, level: 2, rawHeading: "## \(name)", name: name, sets: sets)
  }

  private func makeLoadSet(
    index: Int = 0, weight: Double? = 60, unit: SetUnitView = .kg, reps: UInt32 = 10,
    warmup: Bool = false
  ) -> SetRecord {
    SetRecord(
      index: UInt32(index), raw: "", warmup: warmup, note: nil, rpe: nil,
      body: .load(weight: weight, unit: unit, unitExplicit: true, reps: reps))
  }

  private func makeFocus(
    target: String? = nil,
    previousSets: [SetRecord] = [],
    loggedSets: [SetRecord] = []
  ) -> ExerciseFocusModel {
    let exercise = makeExercise(sets: loggedSets)
    var defaults = SetDefaults()
    if let target {
      defaults.setTarget(target, for: exercise.index)
    }
    if !previousSets.isEmpty {
      defaults.workoutsNewestFirst = [[makeExercise(sets: previousSets)]]
    }
    return ExerciseFocusModel(
      exercise: exercise,
      defaults: defaults,
      send: { _ in true }
    )
  }

  // Case 1: Prescribed live edit propagates (3x10 @ 60kg: edit Set 1 weight to 70 -> Sets 2 & 3 = 70kg x 10)
  func testCase1PrescribedLiveEditPropagates() {
    let focus = makeFocus(target: "3x10 @ 60kg")
    focus.updateDraft(at: 0) { $0.weight = "70" }

    XCTAssertEqual(focus.draft(at: 0).weight, "70")
    XCTAssertEqual(focus.draft(at: 0).reps, "10")
    XCTAssertEqual(focus.draft(at: 1).weight, "70")
    XCTAssertEqual(focus.draft(at: 1).reps, "10")
    XCTAssertEqual(focus.draft(at: 2).weight, "70")
    XCTAssertEqual(focus.draft(at: 2).reps, "10")
  }

  // Case 2: Logged set overrides prescription with zero jump on log
  func testCase2LoggedSetOverridesPrescriptionZeroJump() async {
    let focus = makeFocus(target: "3x10 @ 60kg")
    focus.updateDraft(at: 0) {
      $0.weight = "70"
      $0.reps = "8"
    }
    let beforeSet2 = focus.draft(at: 1)
    let beforeSet3 = focus.draft(at: 2)
    XCTAssertEqual(beforeSet2.weight, "70")
    XCTAssertEqual(beforeSet2.reps, "8")
    XCTAssertEqual(beforeSet3.weight, "70")
    XCTAssertEqual(beforeSet3.reps, "8")

    let logged = await focus.logCurrent()
    XCTAssertTrue(logged)

    let afterSet2 = focus.draft(at: 1)
    let afterSet3 = focus.draft(at: 2)
    XCTAssertEqual(afterSet2.weight, "70")
    XCTAssertEqual(afterSet2.reps, "8")
    XCTAssertEqual(afterSet3.weight, "70")
    XCTAssertEqual(afterSet3.reps, "8")
  }

  // Case 3: Reps-only prescription + history (3x10, previous 80kg x 8)
  func testCase3RepsOnlyPrescriptionWithHistory() async {
    let focus = makeFocus(
      target: "3x10",
      previousSets: [makeLoadSet(weight: 80, reps: 8)]
    )
    XCTAssertEqual(focus.draft(at: 0).weight, "80")
    XCTAssertEqual(focus.draft(at: 0).reps, "10")
    XCTAssertEqual(focus.draft(at: 1).weight, "80")
    XCTAssertEqual(focus.draft(at: 1).reps, "10")

    focus.updateDraft(at: 0) {
      $0.weight = "85"
      $0.reps = "12"
    }
    let logged = await focus.logCurrent()
    XCTAssertTrue(logged)

    XCTAssertEqual(focus.draft(at: 1).weight, "85")
    XCTAssertEqual(focus.draft(at: 1).reps, "12")
    XCTAssertEqual(focus.draft(at: 2).weight, "85")
    XCTAssertEqual(focus.draft(at: 2).reps, "12")
  }

  // Case 4: Explicit upcoming edit pinned per-field before and after logging Set 1
  func testCase4ExplicitUpcomingEditPinnedPerField() async {
    let focus = makeFocus(target: "3x10 @ 60kg")
    focus.updateDraft(at: 2) { $0.weight = "50" }
    focus.updateDraft(at: 0) {
      $0.weight = "70"
      $0.reps = "8"
    }

    XCTAssertEqual(focus.draft(at: 1).weight, "70")
    XCTAssertEqual(focus.draft(at: 1).reps, "8")
    XCTAssertEqual(focus.draft(at: 2).weight, "50")
    XCTAssertEqual(focus.draft(at: 2).reps, "8")

    let logged = await focus.logCurrent()
    XCTAssertTrue(logged)

    XCTAssertEqual(focus.draft(at: 1).weight, "70")
    XCTAssertEqual(focus.draft(at: 1).reps, "8")
    XCTAssertEqual(focus.draft(at: 2).weight, "50")
    XCTAssertEqual(focus.draft(at: 2).reps, "8")
  }

  // Case 5: Warmup isolation (warmup Set 1 never propagates; working Set 1 never overwrites warmup Set 3)
  func testCase5WarmupIsolation() {
    let focus = makeFocus(target: "3x10 @ 60kg")
    // Mark Set 1 as warmup 40kg x 5
    focus.updateDraft(at: 0) {
      $0.warmup = true
      $0.weight = "40"
      $0.reps = "5"
    }
    XCTAssertEqual(focus.draft(at: 1).weight, "60")
    XCTAssertEqual(focus.draft(at: 1).reps, "10")

    // Now test working Set 1 never overwrites warmup Set 3
    let focus2 = makeFocus(target: "3x10 @ 60kg")
    focus2.updateDraft(at: 2) {
      $0.warmup = true
      $0.weight = "30"
      $0.reps = "6"
    }
    focus2.updateDraft(at: 0) {
      $0.weight = "75"
      $0.reps = "8"
    }
    XCTAssertEqual(focus2.draft(at: 1).weight, "75")
    XCTAssertEqual(focus2.draft(at: 1).reps, "8")
    XCTAssertTrue(focus2.draft(at: 2).warmup)
    XCTAssertEqual(focus2.draft(at: 2).weight, "30")
    XCTAssertEqual(focus2.draft(at: 2).reps, "6")
  }

  // Case 6: Unit & bodyweight switch propagates to unedited upcoming sets; explicitly edited keeps its own
  func testCase6UnitAndBodyweightPropagationAndPinning() async {
    let focus = makeFocus(target: "3x10 @ 60kg")
    // Pin Set 3 weight in kg
    focus.updateDraft(at: 2) { $0.weight = "50" }
    // Switch Set 1 unit to lbs
    focus.toggleMassUnit(at: 0)
    XCTAssertEqual(focus.draft(at: 0).unit, .lbs)
    XCTAssertEqual(focus.draft(at: 1).unit, .lbs)
    XCTAssertEqual(focus.draft(at: 2).unit, .kg)
    XCTAssertEqual(focus.draft(at: 2).weight, "50")

    // Switch Set 1 to bodyweight: Set 2 inherits BW, pinned Set 3 stays 50kg
    await focus.toggleBodyweight(at: 0)
    XCTAssertTrue(focus.draft(at: 0).bodyweight)
    XCTAssertTrue(focus.draft(at: 1).bodyweight)
    XCTAssertEqual(focus.draft(at: 1).weight, "")
    XCTAssertFalse(focus.draft(at: 2).bodyweight)
    XCTAssertEqual(focus.draft(at: 2).weight, "50")
  }

  // Case 7: Clear active field to "" keeps active row "" without blanking upcoming sets; retyping propagates
  func testCase7EmptyFieldNonClobber() {
    let focus = makeFocus(target: "3x10 @ 60kg")
    focus.updateDraft(at: 0) { $0.weight = "" }

    XCTAssertEqual(focus.draft(at: 0).weight, "")
    XCTAssertEqual(focus.draft(at: 1).weight, "60")
    XCTAssertEqual(focus.draft(at: 2).weight, "60")

    focus.updateDraft(at: 0) { $0.weight = "72.5" }
    XCTAssertEqual(focus.draft(at: 1).weight, "72.5")
    XCTAssertEqual(focus.draft(at: 2).weight, "72.5")
  }

  // Case 8: iOS unselected card parity (StaticSetPrefill shows logged 70kg x 8 over 3x10 @ 60kg)
  func testCase8StaticSetPrefillLoggedOverridesPrescription() {
    let logged = makeLoadSet(index: 0, weight: 70, unit: .kg, reps: 8)
    let exercise = makeExercise(sets: [logged])
    let targetDraft = SetEntryDraft(exerciseIndex: 0, weight: "60", reps: "10", unit: .kg)
    let resolved = StaticSetPrefill.draft(
      for: exercise, at: 1, previousSessionSets: [], targetDraft: targetDraft)
    XCTAssertEqual(resolved?.weight, "70")
    XCTAssertEqual(resolved?.reps, "8")
  }

  // Helper for ActiveWorkoutModel tests (Cases 9-13)
  private func makeActiveModel(root: URL) async throws -> (ActiveWorkoutModel, ExerciseFocusModel) {
    let vault = VaultStore(internalVaultURL: root.appendingPathComponent("vault"))
    _ = await vault.openInternal()
    let coordinator = SetCommitCoordinator(
      vault: vault, journal: FileRecoveryJournal(root: root.appendingPathComponent("journal")))
    let model = ActiveWorkoutModel(
      coordinator: coordinator, documents: SDKWorkoutTextEditor(),
      sessionRoot: root.appendingPathComponent("session"))
    await WorkoutStarter().begin(title: "Push", exerciseNames: ["Bench Press"], model: model)
    var focusDefaults = model.setDefaults
    focusDefaults.workoutsNewestFirst = [[makeExercise(sets: [makeLoadSet(weight: 60, reps: 10)])]]
    let focus = ExerciseFocusModel(
      exercise: try XCTUnwrap(model.currentExercise), defaults: focusDefaults)
    model.bindFocusDrafts(focus)
    return (model, focus)
  }

  // Case 9: Burst coalescing (20 rapid edits within 100ms -> <= 1 disk write after debounce, final value persisted)
  func testCase9BurstCoalescingWritesAtMostOnce() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let (model, focus) = try await makeActiveModel(root: root)
    model.draftSaveDebounce = .milliseconds(150)

    let writes = OSAllocatedUnfairLock(initialState: 0)
    model.restoreWriter.onWrite = {
      writes.withLock { $0 += 1 }
    }

    for step in 1...20 {
      focus.updateDraft(at: 0) {
        $0.weight = "\(50 + step)"
        $0.reps = "8"
      }
      try await Task.sleep(for: .milliseconds(3))
    }

    // Wait past debounce window
    try await Task.sleep(for: .milliseconds(300))

    XCTAssertLessThanOrEqual(writes.withLock { $0 }, 1)
    let saved = try XCTUnwrap(model.restore.load())
    XCTAssertEqual(saved.exerciseOverlays?[0]?[0]?.weight, "70")
  }

  // Case 10: No stale overwrite race (draft edit to 70, immediate log at 75 before debounce -> logged 75 wins)
  func testCase10NoStaleOverwriteRace() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let (model, focus) = try await makeActiveModel(root: root)
    model.draftSaveDebounce = .milliseconds(120)

    focus.updateDraft(at: 0) {
      $0.weight = "70"
      $0.reps = "8"
    }

    // Immediately log set at 75kg x 8 before debounce fires
    let spec = SetSpec(
      weight: 75, unit: .kg, bodyweight: false, reps: 8, rpe: nil, warmup: false, note: nil,
      duration: nil, distance: nil)
    let saved = await model.applyFocusCommand(.addSet(exerciseIndex: 0, draft: spec))
    XCTAssertTrue(saved)

    // Wait past the original debounce window to confirm no stale draft overwrote the snapshot
    try await Task.sleep(for: .milliseconds(250))

    let restored = try XCTUnwrap(model.restore.load())
    XCTAssertNil(restored.stage)
    XCTAssertEqual(restored.loggedSets.count, 1)
    XCTAssertNil(restored.exerciseOverlays?[0]?[0])
    XCTAssertEqual(model.document?.exercises.first?.sets.count, 1)
  }

  // Case 11: Background/terminate flush persists immediately before debounce
  func testCase11BackgroundFlushPersistsImmediately() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let (model, focus) = try await makeActiveModel(root: root)
    model.draftSaveDebounce = .seconds(5)

    focus.updateDraft(at: 0) {
      $0.weight = "82.5"
      $0.reps = "5"
    }
    XCTAssertTrue(model.flushPendingDraftSave())

    let saved = try XCTUnwrap(model.restore.load())
    XCTAssertEqual(saved.exerciseOverlays?[0]?[0]?.weight, "82.5")
    XCTAssertEqual(saved.exerciseOverlays?[0]?[0]?.reps, "5")
  }

  // Case 12: No spurious outer invalidation (10 updateDraft calls -> 0 ActiveWorkoutModel.objectWillChange emissions)
  func testCase12NoSpuriousOuterInvalidation() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let (model, focus) = try await makeActiveModel(root: root)

    var emissions = 0
    let cancellable = model.objectWillChange.sink { _ in
      emissions += 1
    }
    defer { cancellable.cancel() }

    for step in 1...10 {
      focus.updateDraft(at: 0) {
        $0.weight = "\(60 + step)"
        $0.reps = "8"
      }
    }

    XCTAssertEqual(emissions, 0)
  }

  // Case 13: LiveActivity/Watch dedupe (editing upcoming Set 3 does not redundantly call restActivity.show)
  func testCase13LiveActivityDedupeOnUpcomingEdit() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let (model, focus) = try await makeActiveModel(root: root)
    let spy = SpyRestLiveActivity()
    model.restActivity = spy
    model.liveWorkout.refreshDebounce = .milliseconds(30)

    // Log first set so workout is active (not staged) and LiveActivity is shown
    let spec = SetSpec(
      weight: 60, unit: .kg, bodyweight: false, reps: 10, rpe: nil, warmup: false, note: nil,
      duration: nil, distance: nil)
    let ok = await model.applyFocusCommand(.addSet(exerciseIndex: 0, draft: spec))
    XCTAssertTrue(ok)

    model.liveWorkout.activate()
    await model.liveWorkout.refresh()
    let initialShowCount = spy.showCount
    XCTAssertGreaterThanOrEqual(initialShowCount, 1)

    // Sync focus to updated exercise (1 logged set; active slot is index 1, upcoming Set 3 is index 2)
    focus.exercise = try XCTUnwrap(model.currentExercise)
    focus.updateDraft(at: 2) { $0.weight = "50" }

    // Wait past debounced refresh window and also force a direct refresh
    try await Task.sleep(for: .milliseconds(100))
    await model.liveWorkout.refresh()

    XCTAssertEqual(spy.showCount, initialShowCount)
    await model.liveWorkout.end()?.value
  }
}

@MainActor
private final class SpyRestLiveActivity: RestLiveActivityControlling {
  private(set) var showCount = 0
  private(set) var lastState: WorkoutActivityState?

  func show(sessionID: UUID, state: WorkoutActivityState) async {
    showCount += 1
    lastState = state
  }

  func end(sessionID: UUID) async {}
  func endAll(keeping sessionID: UUID?) async {}
}
