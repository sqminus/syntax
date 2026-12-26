import XCTest

@testable import Syntax

final class VaultStoreTests: XCTestCase {
  private let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)

  override func tearDownWithError() throws {
    if FileManager.default.fileExists(atPath: root.path) {
      try FileManager.default.removeItem(at: root)
    }
  }

  private struct FailedRead: VaultFileCoordinating {
    let error: VaultError

    func coordinate(
      _ claim: VaultClaim, gate: any VaultMutationGate,
      accessor: @escaping @Sendable (URL) -> Void
    ) async -> VaultCoordinationOutcome {
      if case .read = claim { return .failure(error) }
      accessor(claim.url)
      return .success(())
    }
  }

  func testConfirmationPropagatesProviderErrors() async throws {
    for error in [VaultError.missingFolder, .failed, .readOnlyProvider, .staleBookmark] {
      let vault = VaultStore(coordinator: FailedRead(error: error), internalVaultURL: root)
      _ = try await vault.openInternal().get()
      let result = await vault.create(relativePath: UUID().uuidString, contents: Data([1]))
      XCTAssertEqual(result, .failure(error))
    }
  }

  private struct AtomicWriter: VaultFileWriting {
    func itemReplacementDirectory(for target: URL) throws -> URL {
      try SystemVaultFileWriter().itemReplacementDirectory(for: target)
    }
    func replaceItem(at destination: URL, with source: URL) throws {
      throw CocoaError(.fileWriteUnknown)
    }
    func copyItem(at source: URL, to destination: URL) throws {
      try FileManager.default.copyItem(at: source, to: destination)
    }
    func writeAtomic(_ data: Data, to destination: URL) throws {
      try data.write(to: destination, options: .atomic)
    }
  }

  func testFallbackReportsMethodAndRejectsStaleRevision() async throws {
    let vault = VaultStore(internalVaultURL: root, fileWriter: AtomicWriter())
    _ = try await vault.openInternal().get()
    let first = try await vault.create(relativePath: "a", contents: Data([1])).get()
    let next = try await vault.commit(
      relativePath: "a", contents: Data([2]), expectedSHA256: first.sha256).get()
    XCTAssertEqual(next.replaceMethod, "Data.write(.atomic)")
    let stale = await vault.commit(
      relativePath: "a", contents: Data([3]), expectedSHA256: first.sha256)
    XCTAssertEqual(stale, .failure(.conflict(expectedSHA256: first.sha256, actualSHA256: next.sha256)))
    let read = try await vault.read(relativePath: "a").get()
    XCTAssertEqual(read.data, Data([2]))
  }

  func testCancelledWaiterReturnsBeforeReleaseAndNextClaimCompletes() async throws {
    let vault = VaultStore(internalVaultURL: root)
    let (stream, latch) = AsyncStream<Void>.makeStream()
    let entered = expectation(description: "lock held")
    let holder = Task {
      await vault.exclusively(cancelled: ()) {
        entered.fulfill()
        for await _ in stream {}
      }
    }
    await fulfillment(of: [entered], timeout: 3)
    let returned = expectation(description: "cancelled before release")
    let waiter = Task {
      let result = await vault.openInternal()
      XCTAssertEqual(result, .failure(.cancelled))
      returned.fulfill()
    }
    while await vault.queuedCount == 0 { await Task.yield() }
    let next = Task { await vault.openInternal() }
    waiter.cancel()
    await fulfillment(of: [returned], timeout: 3)
    latch.finish()
    await holder.value
    _ = try await next.value.get()
  }

  private struct Interrupt: CommitFaultInjecting {
    func fault(at boundary: CommitFaultBoundary) -> CommitFault? {
      boundary == .afterFileReplace ? CommitFault(boundary: boundary) : nil
    }
  }

  @MainActor
  func testInterruptedStagedCreationRecoversOneSet() async throws {
    let vault = VaultStore(internalVaultURL: root)
    _ = try await vault.openInternal().get()
    let model = ActiveWorkoutModel(
      coordinator: SetCommitCoordinator(
        vault: vault, journal: FileRecoveryJournal(root: root.appending(path: "journal")),
        faults: Interrupt()), documents: SDKWorkoutTextEditor(), sessionRoot: root.appending(path: "state"))
    await WorkoutStarter().begin(title: "Press", exerciseNames: ["Bench Press"], model: model)
    let set = SetSpec(
      weight: 80, unit: .kg, bodyweight: false, reps: 5, rpe: nil, warmup: false, note: nil,
      duration: nil, distance: nil)
    await model.logFirstSet(exerciseIndex: 0, spec: set)
    XCTAssertNotNil(model.pendingSetLog)
    await model.recoverFirstSet()
    XCTAssertTrue(model.acknowledgement.isSaved)
    XCTAssertNil(model.stagedWorkout)
    let path = try XCTUnwrap(model.relativePath)
    let read = try await vault.read(relativePath: path).get()
    let parsed = try parseDocument(markdown: String(decoding: read.data, as: UTF8.self))
    XCTAssertEqual(parsed.exercises.first?.sets.count, 1)
  }

  func testCloseCompletesUnderTaskCancellation() async throws {
    let vault = VaultStore(internalVaultURL: root)
    _ = try await vault.openInternal().get()
    let openBefore = await vault.openRoot()
    XCTAssertNotNil(openBefore)

    let task = Task {
      withUnsafeCurrentTask { $0?.cancel() }
      XCTAssertTrue(Task.isCancelled)
      await vault.close()
    }
    await task.value

    let openAfter = await vault.openRoot()
    XCTAssertNil(openAfter)
  }
}
