import XCTest

@testable import Syntax

final class StagedSessionTests: XCTestCase {
  @MainActor
  func testSetClockRestoresOnlyForSameUnloggedSlot() throws {
    let document = try parseDocument(markdown: "# 2026-06-01 周一训练\n\n## Plank\n")
    let exercise = try XCTUnwrap(document.exercises.first)
    let start = Date(timeIntervalSince1970: 1_760_000_000)
    let now = start.addingTimeInterval(50)
    let set = SetTimerModel.TimedSet(
      exerciseIndex: exercise.index, setIndex: 0, exerciseName: exercise.name, targetSeconds: 90)
    let timer = SetTimerModel(now: { now }, keepAwake: { _ in }, feedback: { _ in })
    timer.restore(.getReady(endsAt: start, set: set), for: exercise)
    XCTAssertEqual(timer.elapsed(at: now), 50)
    timer.cancel()
    let paused = SetTimerModel.Phase.paused(
      elapsed: 15, pausedAt: start.addingTimeInterval(15), run: .init(startedAt: start, set: set))
    timer.restore(paused, for: exercise)
    XCTAssertEqual(timer.elapsed(at: now), 15)
    timer.resume()
    XCTAssertEqual(timer.elapsed(at: now.addingTimeInterval(5)), 20)
    timer.cancel()
    var renamed = exercise
    renamed.name = "自定义"
    timer.restore(paused, for: renamed)
    XCTAssertNil(timer.set)
  }

  @MainActor
  func testResumeBeforeFirstSetRequiresSameVaultAndDoesNotCreateWorkout() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let folder = root.appendingPathComponent("vault")
    let vault = VaultStore(internalVaultURL: folder)
    let coordinator = SetCommitCoordinator(
      vault: vault, journal: FileRecoveryJournal(root: root.appendingPathComponent("journal")))
    @MainActor func model() -> ActiveWorkoutModel {
      ActiveWorkoutModel(
        coordinator: coordinator, documents: SDKWorkoutTextEditor(),
        sessionRoot: root.appendingPathComponent("session"))
    }
    _ = await vault.openInternal()
    let original = model()
    await WorkoutStarter().begin(title: "周一卧推", exerciseNames: ["Bench Press"], model: original)
    _ = await original.updateWorkoutHeader(.note("保留备注"))
    let focus = ExerciseFocusModel(exercise: try XCTUnwrap(original.currentExercise))
    original.bindFocusDrafts(focus)
    focus.updateDraft(at: 0) {
      $0.weight = "62.5"
      $0.unit = .kg
      $0.reps = "8"
      $0.note = "保留原文"
    }
    original.flushPendingDraftSave()
    let saved = try XCTUnwrap(original.restore.load())
    XCTAssertNotNil(saved.stage)
    XCTAssertNil(try original.restore.workoutDraftMarker())
    let presentation = ActiveWorkoutPresentation()
    let reopened = model()
    await vault.close()
    await presentation.resumeOpenWorkout(model: reopened, vault: vault)
    XCTAssertFalse(reopened.hasWorkout)
    XCTAssertEqual(try reopened.restore.load(), saved)
    XCTAssertFalse(reopened.resumeStage(saved, root: root.appendingPathComponent("other")))
    _ = await vault.openInternal()
    await presentation.resumeOpenWorkout(model: reopened, vault: vault)
    XCTAssertEqual(reopened.phase, .staged)
    XCTAssertNil(reopened.relativePath)
    XCTAssertEqual(reopened.document?.heading?.title, "周一卧推")
    XCTAssertEqual(reopened.sessionNote, "保留备注")
    XCTAssertEqual(reopened.currentExercise?.name, "Bench Press")
    XCTAssertEqual(reopened.session?.activityID, saved.activityID)
    XCTAssertNil(reopened.session?.startedAt)
    let spec = try XCTUnwrap(reopened.session?.drafts(for: 0)[0]?.spec())
    XCTAssertEqual(spec.weight, 62.5)
    XCTAssertEqual(spec.reps, 8)
    XCTAssertEqual(spec.note, "保留原文")
    XCTAssertFalse(
      FileManager.default.fileExists(atPath: folder.appendingPathComponent(saved.workoutPath).path))
    await reopened.prepareToClose()
    await reopened.resetAfterWorkout()?.value
    XCTAssertNil(try reopened.restore.load())
  }

  @MainActor
  func testClosingEmptySessionClearsOnlyOwnSnapshot() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let vault = VaultStore(internalVaultURL: root.appendingPathComponent("vault"))
    _ = await vault.openInternal()
    let model = ActiveWorkoutModel(
      coordinator: SetCommitCoordinator(
        vault: vault, journal: FileRecoveryJournal(root: root.appendingPathComponent("journal"))),
      documents: SDKWorkoutTextEditor(), sessionRoot: root.appendingPathComponent("session"))
    await WorkoutStarter().begin(title: "Workout", exerciseNames: [], model: model)
    XCTAssertTrue(model.canCloseEmptyWorkout)
    XCTAssertNil(try model.restore.load())
    XCTAssertFalse(model.hasResumableWorkout)
    _ = await model.updateWorkoutHeader(.note("只保留备注"))
    XCTAssertNotNil(try model.restore.load()?.stage)
    XCTAssertTrue(model.hasResumableWorkout)
    _ = await model.updateWorkoutHeader(.note(""))
    XCTAssertNil(try model.restore.load())
    await model.renameWorkout(to: "周一卧推")
    XCTAssertNotNil(try model.restore.load()?.stage)
    XCTAssertTrue(model.hasResumableWorkout)
    await model.prepareToClose()
    await model.resetAfterWorkout()?.value
    XCTAssertNil(try model.restore.load())
  }
}
