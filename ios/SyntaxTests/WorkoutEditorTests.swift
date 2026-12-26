import XCTest

@testable import Syntax

@MainActor
final class WorkoutEditorTests: XCTestCase {
  private let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
  private let path = "workouts/2026-06-01.workout.md"

  private func coordinator() async throws -> SetCommitCoordinator {
    let vault = VaultStore(internalVaultURL: root)
    _ = try await vault.openInternal().get()
    return SetCommitCoordinator(
      vault: vault, journal: FileRecoveryJournal(root: root.appending(path: "journal")))
  }

  func testStageSaveFinishAndClose() async throws {
    defer { try? FileManager.default.removeItem(at: root) }
    let model = ActiveWorkoutModel(
      coordinator: try await coordinator(), documents: SDKWorkoutTextEditor(),
      sessionRoot: root.appending(path: "state"))
    XCTAssertEqual(model.phase, .idle)
    await WorkoutStarter().begin(title: "Press", exerciseNames: ["Bench Press"], model: model)
    XCTAssertEqual(model.phase, .staged)
    await model.finish()
    XCTAssertEqual(model.phase, .staged)
    await model.prepareToClose()
    XCTAssertEqual(model.phase, .closing)
    XCTAssertFalse(model.canLogSet)
    model.resumeAfterCloseFailure()
    XCTAssertEqual(model.phase, .staged)
    model.draft.weight = "80"
    model.draft.reps = "5"
    await model.logSet()
    XCTAssertEqual(model.phase, .active)
    XCTAssertFalse(WorkoutPhase.savingFirstSet.acceptsSets)
    XCTAssertFalse(WorkoutPhase.finishing.acceptsSets)
    await model.finish()
    XCTAssertEqual(model.phase, .closing)
    XCTAssertNil(model.session)
  }

  func testHistoryEditPreservesLiveDraftAndRefusesFinish() async throws {
    defer { try? FileManager.default.removeItem(at: root) }
    let coordinator = try await coordinator()
    let live = ActiveWorkoutModel(
      coordinator: coordinator, documents: SDKWorkoutTextEditor(),
      sessionRoot: root.appending(path: "state"))
    await WorkoutStarter().begin(title: "Live", exerciseNames: ["Squat"], model: live)
    let before = try XCTUnwrap(live.restore.load())
    let source = "# 2026-06-01 Push\n\nstatus: finished\n\n## Bench Press\n- 80kg × 5\n"
    _ = try await coordinator.vault.create(relativePath: path, contents: Data(source.utf8)).get()
    let editor = SavedWorkoutEditor(coordinator: coordinator, documents: SDKWorkoutTextEditor())
    await editor.load(relativePath: path)
    let exercise = try XCTUnwrap(editor.currentExercise)
    XCTAssertEqual(editor.targetSetCount(for: exercise), 1)
    let finished = await editor.applyFocusCommand(.finishWorkout)
    XCTAssertFalse(finished)
    await editor.renameWorkout(to: "Revised")
    XCTAssertEqual(editor.document?.heading?.title, "Revised")
    let deleted = await editor.applyFocusCommand(.deleteSet(exerciseIndex: 0, setIndex: 0))
    XCTAssertTrue(deleted)
    XCTAssertEqual(editor.currentExercise?.sets.count, 0)
    XCTAssertEqual(editor.document?.metadataValue("status"), "finished")
    XCTAssertEqual(try live.restore.load(), before)
    XCTAssertEqual(live.phase, .staged)
    XCTAssertEqual(live.currentExercise?.name, "Squat")
  }
}
