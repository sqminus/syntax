import Foundation

extension VaultStore {
  /// Moves `workouts/<name>.workout.md` to the vault trash while access to the bookmark is held.
  func deleteWorkout(
    relativePath: String,
    root: URL,
    timeout: Duration = .seconds(30),
    bookmarks: any VaultBookmarkClient = SecurityScopedBookmarkClient()
  ) async -> VaultDeleteResult {
    await exclusively {
      guard self.isOpen(root: root) else { return .missingFolder }
      let url = vaultFileURL(
        root: root, relativePath: relativePath, folder: "workouts", suffix: ".workout.md")
      return await self.deleteFile(url, root: root, timeout: timeout, bookmarks: bookmarks)
    }
  }

  /// Deletes `programs/<slug>.md` while access to the vault bookmark is held.
  func deleteRoutine(
    relativePath: String,
    root: URL,
    timeout: Duration = .seconds(30),
    bookmarks: any VaultBookmarkClient = SecurityScopedBookmarkClient()
  ) async -> VaultDeleteResult {
    await exclusively {
      guard self.isOpen(root: root) else { return .missingFolder }
      let url = vaultFileURL(
        root: root, relativePath: relativePath, folder: "programs", suffix: ".md")
      return await self.deleteFile(url, root: root, timeout: timeout, bookmarks: bookmarks)
    }
  }

  /// Deletes `next.md` at the vault root while access to the vault bookmark is held.
  func deleteNextWorkout(
    root: URL,
    expectedSHA256: String? = nil,
    timeout: Duration = .seconds(30),
    bookmarks: any VaultBookmarkClient = SecurityScopedBookmarkClient()
  ) async -> VaultDeleteResult {
    await exclusively {
      guard expectedSHA256 == nil || self.isOpen(root: root) else { return .missingFolder }
      let url = root.standardizedFileURL.appending(path: NextWorkoutFile.relativePath)
      return await self.deleteFile(
        url, root: root, timeout: timeout, bookmarks: bookmarks, expectedSHA256: expectedSHA256)
    }
  }

  private func deleteFile(
    _ url: URL?,
    root: URL,
    timeout: Duration,
    bookmarks: any VaultBookmarkClient,
    expectedSHA256: String? = nil
  ) async -> VaultDeleteResult {
    guard let url else { return .missingFolder }
    // SAFETY: False means this URL is not a security-scoped bookmark. An external vault
    // returns true, and ending that nest leaves the open vault's access in place.
    let started = bookmarks.beginAccess(to: root)
    defer {
      if started {
        bookmarks.endAccess(to: root)
      }
    }
    switch bookmarks.kind(of: root) {
    case .missing:
      return .missingFolder
    case .readOnlyDirectory:
      return .readOnlyProvider
    case .writableDirectory:
      break
    }
    if expectedSHA256 == nil, let skipped = preflightVaultFile(url) {
      return skipped
    }
    let result = await claimVaultDelete(url, timeout: timeout, expectedSHA256: expectedSHA256)
    if result == .missingFile, bookmarks.kind(of: root) == .missing {
      return .missingFolder
    }
    if result == .deleted, FileManager.default.fileExists(atPath: url.path) {
      return .failed
    }
    return result
  }
}

enum VaultDeleteResult: Equatable, Sendable {
  case deleted
  case missingFile
  case changed(Data, sha256: String)
  case cancelled
  case staleBookmark
  case missingFolder
  case readOnlyProvider
  case timedOut
  case failed
}

/// A direct child of `folder` named `<something><suffix>`, contained in `root`.
private func vaultFileURL(
  root: URL, relativePath: String, folder: String, suffix: String
) -> URL? {
  let parts = relativePath.split(separator: "/", omittingEmptySubsequences: false)
  guard parts.count == 2, parts[0] == folder else { return nil }
  let name = String(parts[1])
  guard name.hasSuffix(suffix), name != suffix else { return nil }
  let rootURL = root.standardizedFileURL
  let url = rootURL.appending(path: relativePath).standardizedFileURL
  let rootPath = rootURL.path.hasSuffix("/") ? rootURL.path : rootURL.path + "/"
  guard url.path.hasPrefix(rootPath) else { return nil }
  return url
}

private func preflightVaultFile(_ url: URL) -> VaultDeleteResult? {
  var directory = ObjCBool(false)
  let exists = FileManager.default.fileExists(atPath: url.path, isDirectory: &directory)
  if !exists {
    return .deleted
  }
  if directory.boolValue {
    return .failed
  }
  return nil
}

private func claimVaultDelete(
  _ url: URL, timeout: Duration, expectedSHA256: String?
) async -> VaultDeleteResult {
  let clock = SystemVaultClock()
  let gate = DeleteMutationGate(deadline: clock.now().advanced(by: timeout), clock: clock)
  if gate.hasExpired() {
    return .timedOut
  }
  let box = VaultCaptureBox<VaultDeleteResult>()
  let holder = VaultCoordinatorBox()
  return await withTaskCancellationHandler {
    await withCheckedContinuation { continuation in
      let once = VaultResumeOnce(continuation)
      scheduleVaultDelete(
        url, gate: gate, box: box, holder: holder, once: once, expectedSHA256: expectedSHA256)
    }
  } onCancel: {
    gate.cancel()
    holder.cancel()
  }
}

private func scheduleVaultDelete(
  _ url: URL,
  gate: DeleteMutationGate,
  box: VaultCaptureBox<VaultDeleteResult>,
  holder: VaultCoordinatorBox,
  once: VaultResumeOnce<VaultDeleteResult>,
  expectedSHA256: String?
) {
  let work = DispatchQueue(label: "com.yuanjiasu.syntax.vault-delete")
  work.async {
    performVaultDelete(
      url, gate: gate, box: box, holder: holder, once: once, expectedSHA256: expectedSHA256)
  }
  let delay = gate.remainingSeconds()
  let timer = DispatchQueue(label: "com.yuanjiasu.syntax.vault-delete-timer")
  let expireClaim: @Sendable () -> Void = {
    gate.expire()
    holder.cancel()
  }
  if delay <= 0 {
    timer.async(execute: expireClaim)
  } else {
    timer.asyncAfter(deadline: .now() + delay, execute: expireClaim)
  }
}

private func performVaultDelete(
  _ url: URL,
  gate: DeleteMutationGate,
  box: VaultCaptureBox<VaultDeleteResult>,
  holder: VaultCoordinatorBox,
  once: VaultResumeOnce<VaultDeleteResult>,
  expectedSHA256: String?
) {
  if gate.hasExpired() {
    once.resume(gate.result)
    return
  }
  let coordinator = NSFileCoordinator()
  holder.store(coordinator)
  var coordinationError: NSError?
  // WHY: `.forReplacing` hands back a URL for a new file. Deleting that URL can
  // leave the original in place when a presenter is involved.
  coordinator.coordinate(
    writingItemAt: url, options: .forDeleting, error: &coordinationError
  ) { coordinated in
    guard gate.allowMutation() else { return }
    box.set(removeVaultFile(at: coordinated, expectedSHA256: expectedSHA256, gate: gate))
  }
  holder.clear()
  if let recorded = box.get() {
    once.resume(recorded)
    return
  }
  if gate.hasExpired() {
    once.resume(gate.result)
    return
  }
  if let coordinationError {
    if expectedSHA256 != nil, isMissingFile(coordinationError) {
      once.resume(.missingFile)
    } else {
      once.resume(deleteResult(for: coordinationError))
    }
    return
  }
  once.resume(.failed)
}

private func removeVaultFile(
  at url: URL, expectedSHA256: String?, gate: DeleteMutationGate
) -> VaultDeleteResult {
  do {
    if let expectedSHA256 {
      let data = try Data(contentsOf: url)
      let digest = FileDigest.sha256(data)
      guard digest == expectedSHA256 else { return .changed(data, sha256: digest) }
      guard gate.allowMutation() else { return gate.result }
    }
    try VaultTrash.retire(url)
    return .deleted
  } catch let error as NSError {
    if isMissingFile(error) {
      return expectedSHA256 == nil ? .deleted : .missingFile
    }
    return deleteResult(for: error)
  }
}

private func deleteResult(for error: NSError) -> VaultDeleteResult {
  switch vaultFailureKind(error) {
  case .cancelled:
    return .cancelled
  case .staleBookmark:
    return .staleBookmark
  case .missingFolder:
    return .missingFolder
  case .readOnlyProvider:
    return .readOnlyProvider
  case .timedOut:
    return .timedOut
  case .failed:
    return .failed
  }
}

private func isMissingFile(_ error: NSError) -> Bool {
  if error.domain == NSPOSIXErrorDomain, error.code == Int(ENOENT) {
    return true
  }
  guard error.domain == NSCocoaErrorDomain else { return false }
  let code = CocoaError.Code(rawValue: error.code)
  return code == .fileNoSuchFile || code == .fileReadNoSuchFile
}

private final class DeleteMutationGate: @unchecked Sendable {
  private let lock = NSLock()
  private var expired = false
  private var cancelled = false
  private let deadline: ContinuousClock.Instant
  private let clock: any VaultClock

  init(deadline: ContinuousClock.Instant, clock: any VaultClock) {
    self.deadline = deadline
    self.clock = clock
  }

  func expire() {
    lock.lock()
    expired = true
    lock.unlock()
  }

  func cancel() {
    lock.lock()
    cancelled = true
    expired = true
    lock.unlock()
  }

  func hasExpired() -> Bool {
    lock.lock()
    defer { lock.unlock() }
    if expired || clock.now() >= deadline {
      expired = true
      return true
    }
    return false
  }

  func allowMutation() -> Bool {
    lock.lock()
    let blocked = cancelled || expired || clock.now() >= deadline
    if blocked {
      expired = true
    }
    lock.unlock()
    return !blocked
  }

  var result: VaultDeleteResult {
    lock.lock()
    defer { lock.unlock() }
    if cancelled {
      return .cancelled
    }
    if expired || clock.now() >= deadline {
      return .timedOut
    }
    return .failed
  }

  func remainingSeconds() -> Double {
    let now = clock.now()
    if hasExpired() || now >= deadline {
      return 0
    }
    let parts = now.duration(to: deadline).components
    let fraction = Double(parts.attoseconds) / 1_000_000_000_000_000_000
    return Double(parts.seconds) + fraction
  }
}
