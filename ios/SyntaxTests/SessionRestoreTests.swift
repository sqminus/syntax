import XCTest

@testable import Syntax

final class SessionRestoreTests: XCTestCase {
  private var root: URL!

  override func setUpWithError() throws {
    root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
  }

  override func tearDownWithError() throws {
    try? FileManager.default.removeItem(at: root)
  }

  private var file: URL { root.appendingPathComponent("active-session.json") }
  private var quarantine: URL { root.appendingPathComponent("quarantine") }

  private func quarantined() throws -> [String] {
    guard FileManager.default.fileExists(atPath: quarantine.path) else { return [] }
    return try FileManager.default.contentsOfDirectory(atPath: quarantine.path).sorted()
  }

  func testLegacyV1SnapshotMigratesIntoV2Shape() throws {
    let activity = UUID()
    let legacy = """
      {
        "workoutPath": "workouts/a.workout.md",
        "currentExerciseIndex": 1,
        "overlays": {"0": {"exerciseIndex": 1, "kind": "load", "weight": "60", "reps": "5",
          "unit": "kg", "bodyweight": false, "distance": "", "duration": "", "load": "",
          "rpe": "", "warmup": false, "note": "keep"}},
        "loggedSets": [{"exerciseIndex": 0, "text": ""}],
        "startedAt": 100,
        "restDeadline": 190,
        "restExerciseIndex": 1,
        "restTotalSeconds": 90,
        "activityID": "\(activity.uuidString)",
        "activityStartedAt": 50
      }
      """
    try Data(legacy.utf8).write(to: file)
    let snapshot = try XCTUnwrap(SessionRestore(root: root).load())
    XCTAssertEqual(snapshot.workoutPath, "workouts/a.workout.md")
    XCTAssertEqual(snapshot.loggedSets, [SessionLoggedSet(exerciseIndex: 0, text: "")])
    XCTAssertEqual(
      snapshot.rest,
      RestState(
        deadline: Date(timeIntervalSinceReferenceDate: 190), exerciseIndex: 1, totalSeconds: 90))
    XCTAssertEqual(
      snapshot.activity,
      ActivityState(id: activity, startedAt: Date(timeIntervalSinceReferenceDate: 50)))
    XCTAssertEqual(snapshot.exerciseOverlays?[1]?[0]?.weight, "60")
    XCTAssertEqual(snapshot.exerciseOverlays?[1]?[0]?.note, "keep")
    let restored = WorkoutSession(snapshot: snapshot)
    XCTAssertEqual(restored.drafts(for: 1)[0]?.weight, "60")
    XCTAssertEqual(restored.activityID, activity)
    XCTAssertEqual(restored.restTotalSeconds, 90)
  }

  func testLegacyOrphanRestFieldsDecodeToNoRest() throws {
    let legacy = """
      {"workoutPath": "a.md", "currentExerciseIndex": 0, "loggedSets": [],
       "restExerciseIndex": 2, "restTotalSeconds": 60}
      """
    try Data(legacy.utf8).write(to: file)
    let snapshot = try XCTUnwrap(SessionRestore(root: root).load())
    XCTAssertNil(snapshot.rest)
    XCTAssertNil(snapshot.activity)
  }

  func testV2RoundTripKeepsAtomicStateAndOmitsLegacyKeys() throws {
    let start = Date(timeIntervalSince1970: 1_760_000_000)
    let draft = SetEntryDraft(weight: "62.5", reps: "8", unit: .kg, note: "x")
    let snapshot = SessionSnapshot(
      workoutPath: "a.md", currentExerciseIndex: 0,
      loggedSets: [SessionLoggedSet(exerciseIndex: 0, text: "")], startedAt: start,
      rest: RestState(deadline: start.addingTimeInterval(90), exerciseIndex: 0, totalSeconds: 90),
      exerciseOverlays: [0: [1: SetOverlay(draft)]],
      activity: ActivityState(id: UUID(), startedAt: start))
    let restore = SessionRestore(root: root)
    try restore.save(snapshot)
    XCTAssertEqual(try restore.load(), snapshot)
    let json = try XCTUnwrap(
      JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
    XCTAssertEqual(json["schemaVersion"] as? Int, SessionSnapshot.schemaVersion)
    XCTAssertEqual(SessionSnapshot.schemaVersion, 2)
    XCTAssertNotNil(json["rest"])
    XCTAssertNotNil(json["activity"])
    for key in [
      "overlays", "restDeadline", "restExerciseIndex", "restTotalSeconds", "activityID",
      "activityStartedAt",
    ] {
      XCTAssertNil(json[key], key)
    }
  }

  @MainActor
  func testCorruptSnapshotIsQuarantinedAndRestoreStartsClean() async throws {
    try Data("{\"workoutPath\": ".utf8).write(to: file)
    let vault = VaultStore(internalVaultURL: root.appendingPathComponent("vault"))
    var staleCalls = 0
    let restore = SessionRestore(root: root)
    let path = await restore.resumablePath(vault: vault) { staleCalls += 1 }
    XCTAssertNil(path)
    XCTAssertEqual(staleCalls, 1)
    XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
    let kept = try quarantined()
    XCTAssertEqual(kept.count, 1)
    XCTAssertTrue(kept[0].hasPrefix("active-session-"))
    XCTAssertEqual(
      try Data(contentsOf: quarantine.appendingPathComponent(kept[0])),
      Data("{\"workoutPath\": ".utf8))
    XCTAssertNil(try restore.load())
    let again = await restore.resumablePath(vault: vault)
    XCTAssertNil(again)
  }

  func testQuarantineKeepsOnlyMostRecentFiles() throws {
    let restore = SessionRestore(root: root)
    let base = Date(timeIntervalSince1970: 1_760_000_000)
    for offset in 0..<(SessionRestore.quarantineLimit + 2) {
      try Data("bad \(offset)".utf8).write(to: file)
      try restore.quarantine(now: base.addingTimeInterval(Double(offset)))
    }
    let kept = try quarantined()
    XCTAssertEqual(kept.count, SessionRestore.quarantineLimit)
    XCTAssertEqual(
      try String(contentsOf: quarantine.appendingPathComponent(kept.last!), encoding: .utf8),
      "bad \(SessionRestore.quarantineLimit + 1)")
    XCTAssertEqual(
      try String(contentsOf: quarantine.appendingPathComponent(kept.first!), encoding: .utf8),
      "bad 2")
  }
}
