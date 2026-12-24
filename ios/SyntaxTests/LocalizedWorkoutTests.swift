import XCTest

@testable import Syntax

final class LocalizedWorkoutTests: XCTestCase {
  func testTranslatedSelectionRestoresSameSessionAndSetDraft() throws {
    let url = try XCTUnwrap(Bundle.main.url(forResource: "exercise-catalog", withExtension: "json"))
    let data = try Data(contentsOf: url)
    let base = try ExerciseCatalog.load(from: data)
    let chinese = try XCTUnwrap(
      CatalogLocalization.load(bundle: .main, language: "zh-Hans", catalog: data))
    let selected = try XCTUnwrap(
      CatalogSearch.results(in: chinese.localizeBuiltins(base), query: "平板卧推").first)
    let english = try XCTUnwrap(CatalogSearch.results(in: base, query: "Bench Press").first)
    XCTAssertEqual(selected.catalogID, english.catalogID)
    let draft = SetEntryDraft(weight: "62.5", reps: "8", unit: .kg, note: "周一卧推")
    let start = Date(timeIntervalSince1970: 1_760_000_000)
    let snapshot = SessionSnapshot(
      workoutPath: "周一卧推.md", currentExerciseIndex: 0,
      loggedSets: [], startedAt: start,
      rest: RestState(deadline: start.addingTimeInterval(90), exerciseIndex: 0),
      exerciseOverlays: [0: [0: SetOverlay(draft)]], exerciseHeadings: ["## " + selected.name], loggedSetCounts: [0])
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let restore = SessionRestore(root: root)
    try restore.save(snapshot)
    let reopened = try XCTUnwrap(restore.load())
    XCTAssertEqual(reopened, snapshot)
    XCTAssertEqual(reopened.exerciseHeadings, ["## " + english.name])
    let recovered = try XCTUnwrap(reopened.exerciseOverlays?[0]?[0]?.draft)
    XCTAssertEqual(recovered, draft)
    let spec = try XCTUnwrap(recovered.spec())
    XCTAssertEqual(spec.weight, 62.5)
    XCTAssertEqual(spec.reps, 8)
    XCTAssertEqual(spec.note, "周一卧推")
  }

  func testOnlyAnEditedHeadingOrNoteMakesAnEmptyWorkoutResumable() throws {
    func document(_ title: String, note: String? = nil) throws -> DocumentView {
      let header = try applyCommand(
        markdown: "status: in-progress\n" + WorkoutNote.markdown(note),
        command: .startWorkout(title: title, date: "2026-06-01"))
      return try parseDocument(markdown: header.candidateMarkdown)
    }
    XCTAssertFalse(try document(RoutineGenerator.freestyleTitle).hasStagedContent)
    XCTAssertTrue(try document("周一卧推").hasStagedContent)
    XCTAssertTrue(try document(RoutineGenerator.freestyleTitle, note: "保留备注").hasStagedContent)
  }

  func testUnloggedSessionRestoresDraftWithoutStartingWorkoutClock() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let vault = root.appendingPathComponent("vault")
    let restore = SessionRestore(root: root.appendingPathComponent("app"))
    let start = try applyCommand(
      markdown: "status: in-progress\n> 保留备注\n",
      command: .startWorkout(title: "周一卧推", date: "2026-06-01"))
    let source = try editHeading(
      markdown: start.candidateMarkdown, edit: .appendExercises(names: ["Bench Press", "Plank"])
    ).candidateMarkdown
    let view = try parseDocument(markdown: source)
    let session = WorkoutSession(workoutPath: "workouts/2026-06-01_120000.workout.md")
    let draft = SetEntryDraft(weight: "62.5", reps: "8", unit: .kg, note: "保留原文")
    session.setDrafts([0: draft], for: 0)
    var snapshot = session.snapshot
    snapshot.stage = StagedSession(
      root: vault, markdown: source, upNextDigest: "next", scheduledDate: nil,
      scheduledRevision: nil)
    snapshot.exerciseHeadings = view.exercises.map(\.rawHeading)
    snapshot.loggedSetCounts = [0, 0]
    snapshot.currentExerciseIndex = 1
    let timed = SetTimerModel.TimedSet(
      exerciseIndex: 1, setIndex: 0, exerciseName: "Plank", targetSeconds: 90)
    let started = Date(timeIntervalSince1970: 1_760_000_000)
    snapshot.timedSet = .running(.init(startedAt: started, set: timed))
    try restore.save(snapshot)
    XCTAssertNil(try restore.workoutDraftMarker())
    var saved = try XCTUnwrap(restore.load())
    let recovered = try XCTUnwrap(saved.stage)
    XCTAssertEqual(recovered.markdown, source)
    let reopened = try parseDocument(markdown: recovered.markdown)
    XCTAssertEqual(reopened.heading?.title, "周一卧推")
    XCTAssertEqual(reopened.editability, .editable)
    XCTAssertTrue(reopened.hasStagedContent)
    XCTAssertTrue(reopened.formatted.contains("保留备注"))
    saved.reconcileExercises(reopened.exercises)
    let resumed = WorkoutSession(snapshot: saved)
    XCTAssertEqual(resumed.drafts(for: 0)[0], draft)
    XCTAssertEqual(resumed.currentExerciseIndex, 1)
    XCTAssertEqual(resumed.activityID, session.activityID)
    XCTAssertNil(resumed.startedAt)
    XCTAssertTrue(resumed.loggedSets.isEmpty)
    guard case .running(let run) = saved.timedSet else { return XCTFail("Missing set clock") }
    XCTAssertEqual(run.targetAt, started.addingTimeInterval(90))
    XCTAssertFalse(FileManager.default.fileExists(atPath: vault.path))
  }

  func testPRSearchPreservesOriginalIdentity() {
    let rows = ["Bench Press", "周一卧推"].map { HistoryRecordRow(name: $0, units: []) }
    let matched = HistoryPersonalRecords.matching(rows, query: "卧推", includeLocalizedNames: true)
    XCTAssertEqual(matched.map(\.id), rows.map(\.id))
    XCTAssertEqual(HistoryPersonalRecords.matching(rows, query: "卧推").map(\.name), ["周一卧推"])
  }
}
