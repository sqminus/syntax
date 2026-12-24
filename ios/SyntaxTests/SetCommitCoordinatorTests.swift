import XCTest

@testable import Syntax

final class SetCommitCoordinatorTests: XCTestCase {
  private let path = "workouts/2026-06-01_090000.workout.md"
  private let source = "# 2026-06-01 Push\n\n## Bench Press\n- 80kg × 5\n"

  private struct Fault: CommitFaultInjecting {
    let boundary: CommitFaultBoundary

    func fault(at boundary: CommitFaultBoundary) -> CommitFault? {
      boundary == self.boundary ? CommitFault(boundary: boundary) : nil
    }
  }

  private struct Fixture {
    let root: URL
    let vault: VaultStore
    let journal: FileRecoveryJournal
    let file: URL

    func coordinator(faults: (any CommitFaultInjecting)? = nil) -> SetCommitCoordinator {
      SetCommitCoordinator(vault: vault, journal: journal, faults: faults)
    }

    func text() throws -> String {
      try String(contentsOf: file, encoding: .utf8)
    }

    func setCount() throws -> Int {
      try parseDocument(markdown: text()).exercises.first?.sets.count ?? 0
    }

    func pending() async throws -> [RecoveryJournalEntry] {
      let key = await vault.recoveryVaultKey()
      return try journal.entries(vaultKey: XCTUnwrap(key))
    }

    func assertJournal(count: Int, line: UInt = #line) async throws {
      let entries = try await pending()
      XCTAssertEqual(entries.count, count, line: line)
    }
  }

  private func makeFixture() async throws -> Fixture {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let folder = root.appendingPathComponent("vault")
    let file = folder.appendingPathComponent(path)
    try FileManager.default.createDirectory(
      at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data(source.utf8).write(to: file)
    let vault = VaultStore(internalVaultURL: folder)
    _ = await vault.openInternal()
    return Fixture(
      root: root, vault: vault,
      journal: FileRecoveryJournal(root: root.appendingPathComponent("journal")), file: file)
  }

  private func addSet(_ digest: String, id: UUID = UUID()) -> EditCommand {
    let spec = SetSpec(
      weight: 100, unit: .kg, bodyweight: false, reps: 3, rpe: nil, warmup: false, note: nil,
      duration: nil, distance: nil)
    return EditCommand(
      id: id, relativePath: path, readDigest: digest,
      mutation: .addSet(exerciseIndex: 0, draft: spec))
  }

  private func digest(_ coordinator: SetCommitCoordinator) async throws -> String {
    try await coordinator.readRevision(relativePath: path).get().digest
  }

  func testCommitWritesSetToWorkoutFile() async throws {
    let fixture = try await makeFixture()
    defer { try? FileManager.default.removeItem(at: fixture.root) }
    let coordinator = fixture.coordinator()
    let ack = try await coordinator.commit(addSet(try await digest(coordinator)))
    XCTAssertTrue(ack.isSaved, "\(ack)")
    XCTAssertTrue(try fixture.text().contains("100kg × 3"))
    XCTAssertEqual(try fixture.setCount(), 2)
    if case .saved(let notice) = ack {
      XCTAssertEqual(notice.digest, FileDigest.sha256(Data(try fixture.text().utf8)))
    }
    try await fixture.assertJournal(count: 0)
  }

  func testRecoverRetriesJournaledCandidateOnce() async throws {
    let fixture = try await makeFixture()
    defer { try? FileManager.default.removeItem(at: fixture.root) }
    let broken = fixture.coordinator(faults: Fault(boundary: .afterJournalWrite))
    let command = addSet(try await digest(broken))
    do {
      _ = try await broken.commit(command)
      XCTFail("expected fault")
    } catch let fault as CommitFault {
      XCTAssertEqual(fault.boundary, .afterJournalWrite)
    }
    XCTAssertEqual(try fixture.text(), source)
    let stuckIDs = try await fixture.pending().map(\.commandID)
    XCTAssertEqual(stuckIDs, [command.id])

    let coordinator = fixture.coordinator()
    let ack = await coordinator.recover()
    XCTAssertTrue(ack.isSaved, "\(ack)")
    XCTAssertEqual(ack.commandID, command.id)
    XCTAssertEqual(try fixture.setCount(), 2)
    try await fixture.assertJournal(count: 0)

    let again = await coordinator.recover()
    XCTAssertEqual(again, .idle)
    XCTAssertEqual(try fixture.setCount(), 2)
  }

  func testRecoverConfirmsWrittenCandidateWithoutRewriting() async throws {
    let fixture = try await makeFixture()
    defer { try? FileManager.default.removeItem(at: fixture.root) }
    let broken = fixture.coordinator(faults: Fault(boundary: .beforeConfirm))
    let command = addSet(try await digest(broken))
    do {
      _ = try await broken.commit(command)
      XCTFail("expected fault")
    } catch let fault as CommitFault {
      XCTAssertEqual(fault.boundary, .beforeConfirm)
    }
    let written = try fixture.text()
    XCTAssertEqual(try fixture.setCount(), 2)
    try await fixture.assertJournal(count: 1)

    let ack = await fixture.coordinator().recover(commandID: command.id)
    XCTAssertTrue(ack.isSaved, "\(ack)")
    XCTAssertEqual(try fixture.text(), written)
    XCTAssertEqual(try fixture.setCount(), 2)
    try await fixture.assertJournal(count: 0)
  }

  func testRecoverHoldsForReviewWhenFileChangedElsewhere() async throws {
    let fixture = try await makeFixture()
    defer { try? FileManager.default.removeItem(at: fixture.root) }
    let broken = fixture.coordinator(faults: Fault(boundary: .afterJournalWrite))
    let command = addSet(try await digest(broken))
    _ = try? await broken.commit(command)
    let external = source + "- 90kg × 2\n"
    try Data(external.utf8).write(to: fixture.file)

    let ack = await fixture.coordinator().recover()
    guard case .needsReview(let hold) = ack else {
      return XCTFail("\(ack)")
    }
    XCTAssertEqual(hold.commandID, command.id)
    XCTAssertEqual(try fixture.text(), external)
    try await fixture.assertJournal(count: 1)

    let dropped = await fixture.coordinator().discard(ack)
    XCTAssertEqual(dropped, .idle)
    try await fixture.assertJournal(count: 0)
    XCTAssertEqual(try fixture.text(), external)
  }

  func testRepeatingSameCommandDoesNotDuplicateSet() async throws {
    let fixture = try await makeFixture()
    defer { try? FileManager.default.removeItem(at: fixture.root) }
    let coordinator = fixture.coordinator()
    let command = addSet(try await digest(coordinator))
    let first = try await coordinator.commit(command)
    XCTAssertTrue(first.isSaved, "\(first)")
    let written = try fixture.text()

    let second = try await coordinator.commit(command)
    guard case .conflict(let hold) = second else {
      return XCTFail("\(second)")
    }
    XCTAssertEqual(hold.commandID, command.id)
    XCTAssertEqual(try fixture.text(), written)
    XCTAssertEqual(try fixture.setCount(), 2)
    let recovered = await coordinator.recover()
    XCTAssertEqual(recovered, .idle)
    try await fixture.assertJournal(count: 0)
  }

  func testCommitWhileSamePathPendingDoesNotWrite() async throws {
    let fixture = try await makeFixture()
    defer { try? FileManager.default.removeItem(at: fixture.root) }
    let broken = fixture.coordinator(faults: Fault(boundary: .afterJournalWrite))
    let revision = try await digest(broken)
    let stuck = addSet(revision)
    _ = try? await broken.commit(stuck)

    let coordinator = fixture.coordinator()
    let retry = try await coordinator.commit(addSet(revision))
    XCTAssertEqual(
      retry, .pending(EditNotice(commandID: stuck.id, message: EditCopy.stillPending, digest: nil)))
    XCTAssertEqual(try fixture.text(), source)

    let recovered = await coordinator.recover()
    XCTAssertTrue(recovered.isSaved, "\(recovered)")
    XCTAssertEqual(try fixture.setCount(), 2)
  }

  func testFinishingTwiceLeavesFileIntact() async throws {
    let fixture = try await makeFixture()
    defer { try? FileManager.default.removeItem(at: fixture.root) }
    let coordinator = fixture.coordinator()
    let finish = EditCommand(
      id: UUID(), relativePath: path, readDigest: try await digest(coordinator),
      mutation: .finishWorkout)
    let first = try await coordinator.commit(finish)
    XCTAssertTrue(first.isSaved, "\(first)")
    let finished = try fixture.text()

    let second = try await coordinator.commit(finish)
    guard case .conflict = second else {
      return XCTFail("\(second)")
    }
    XCTAssertEqual(try fixture.text(), finished)
    XCTAssertEqual(try fixture.setCount(), 1)
    XCTAssertNoThrow(try parseDocument(markdown: finished))
    try await fixture.assertJournal(count: 0)
  }
}
