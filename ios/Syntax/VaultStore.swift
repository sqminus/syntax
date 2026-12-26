import Foundation

/// Serial owner of the internal vault and a security-scoped external vault.
///
/// The external folder is the one the system file picker returns (iCloud Drive,
/// On My iPhone, or an Obsidian folder). Bookmark persistence, security-scoped
/// access, `NSFileCoordinator` claims, conflict checks, and commit confirmation
/// all run in this actor. The Rust SDK is not called. It only parses and edits
/// text values the caller already holds; it does not read or write disk.
///
/// A failed external open never creates a replacement vault. The internal
/// container is created only by `openInternal()`.
actor VaultStore {
  private let bookmarks: any VaultBookmarkClient
  private let coordinator: any VaultFileCoordinating
  let persistence: any VaultBookmarkPersistence
  private let internalVaultURL: URL
  private let clock: any VaultClock
  private let fileWriter: any VaultFileWriting
  private let scope = SecurityScope()
  private var opened: OpenedVault?
  private var ignoreSavedRestore = false
  private var busy = false
  private var waiters: [(id: UUID, continuation: CheckedContinuation<Bool, Never>)] = []

  init(
    bookmarks: any VaultBookmarkClient = SecurityScopedBookmarkClient(),
    coordinator: any VaultFileCoordinating = SystemVaultFileCoordinator(),
    persistence: any VaultBookmarkPersistence = UserDefaultsVaultBookmarkPersistence(),
    internalVaultURL: URL? = nil,
    clock: any VaultClock = SystemVaultClock(),
    fileWriter: any VaultFileWriting = SystemVaultFileWriter()
  ) {
    self.bookmarks = bookmarks
    self.coordinator = coordinator
    self.persistence = persistence
    self.internalVaultURL = internalVaultURL ?? Self.defaultInternalVaultURL()
    self.clock = clock
    self.fileWriter = fileWriter
  }

  /// Records that the person picked a folder, so a late bookmark restore cannot
  /// replace that pick.
  func noteUserSelection() {
    ignoreSavedRestore = true
  }

  /// Drops the open vault and stops security-scoped access, if any is held.
  func close() async {
    await exclusivelyUncancellable {
      self.opened = nil
      self.scope.release()
    }
  }

  /// Creates the app-container vault. This is the only path that creates one.
  func openInternal(timeout: Duration = .seconds(30)) async -> VaultOpenResult {
    await exclusively(cancelled: .failure(.cancelled)) {
      let deadline = self.deadline(timeout)
      if let stop = self.stopKind(deadline) {
        return .failure(stop)
      }
      let url = self.internalVaultURL
      do {
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
      } catch let error as NSError {
        return .failure(vaultFailureKind(error))
      }
      if self.expired(deadline) {
        return .failure(.timedOut)
      }
      let readOnly = Self.folderIsReadOnly(url)
      let session = VaultSession(
        kind: .internalContainer,
        root: url,
        writable: !readOnly
      )
      self.adopt(session)
      return .success(session)
    }
  }

  /// Opens a folder from the system file picker. Cancellation, a stale grant,
  /// a missing folder, a read-only provider, and a timeout do not create a vault.
  func openExternal(
    _ selection: VaultPickerSelection,
    timeout: Duration = .seconds(30)
  ) async -> VaultOpenResult {
    await exclusively(cancelled: .failure(.cancelled)) {
      let deadline = self.deadline(timeout)
      if let stop = self.stopKind(deadline) {
        return .failure(stop)
      }
      switch selection {
      case .cancelled:
        return .failure(.cancelled)
      case .selected(let url):
        return self.adoptExternal(
          url,
          isStale: false,
          deadline: deadline
        )
      }
    }
  }

  /// Restores the saved external bookmark. Returns nil when nothing is saved.
  /// Never creates a vault, including when the bookmark is stale or the folder is gone.
  func restoreExternal(timeout: Duration = .seconds(30)) async -> VaultOpenResult? {
    await exclusively(cancelled: .failure(.cancelled)) {
      if self.ignoreSavedRestore {
        return nil
      }
      let deadline = self.deadline(timeout)
      if let stop = self.stopKind(deadline) {
        return .failure(stop)
      }
      guard let data = self.persistence.load() else {
        return nil
      }
      let resolution = self.bookmarks.resolve(data)
      if self.ignoreSavedRestore {
        return nil
      }
      if self.expired(deadline) {
        return .failure(.timedOut)
      }
      switch resolution {
      case .failure(let error):
        return .failure(error)
      case .success((let url, _)) where DefaultVaultFolder.isAppOwned(url):
        self.persistence.clear()
        return self.adoptContainer(url)
      case .success((let url, let isStale)):
        return self.adoptExternal(
          url,
          isStale: isStale,
          deadline: deadline,
          restoredBookmark: data
        )
      }
    }
  }

  func read(
    relativePath: String, root: URL? = nil, timeout: Duration = .seconds(30)
  ) async -> VaultReadResult {
    await exclusively(cancelled: .failure(.cancelled)) {
      if let root, !self.isOpen(root: root) { return .failure(.missingFolder) }
      return await self.readLocked(relativePath: relativePath, timeout: timeout)
    }
  }

  func isOpenWritable() -> Bool {
    opened?.session.writable == true
  }

  func openRoot() -> URL? {
    opened?.session.root
  }

  func isOpen(root: URL) -> Bool {
    opened?.session.root.standardizedFileURL.path == root.standardizedFileURL.path
  }

  /// App-local journal key for the open vault. This is not a workout id.
  func recoveryVaultKey() -> String? {
    opened?.recoveryKey
  }

  func calendarVaultKey() -> String? {
    guard let opened else { return nil }
    let root = opened.session.root
    if opened.recoveryKey != "internal"
      || root.standardizedFileURL == internalVaultURL.standardizedFileURL
    {
      return opened.recoveryKey
    }
    return Self.externalRecoveryFolderKey(root)
  }

  func inspectOpenVault(
    workoutCount: Int? = nil, timeout: Duration = .seconds(30)
  ) async -> VaultInspectResult {
    await exclusively(cancelled: .failure(.cancelled)) {
      guard let opened = self.opened else {
        return .failure(.missingFolder)
      }
      let deadline = self.deadline(timeout)
      if let stop = self.stopKind(deadline) {
        return .failure(stop)
      }
      let box = VaultCaptureBox<VaultInspectResult>()
      let outcome = await self.coordinator.coordinate(
        .read(opened.session.root),
        gate: DeadlineGate(deadline: deadline, clock: self.clock)
      ) { url in
        do {
          box.set(.success(try VaultScanner.inspect(url, workoutCount: workoutCount)))
        } catch let error as NSError {
          box.set(.failure(vaultFailureKind(error)))
        }
      }
      if let failure = self.coordinationFailure(outcome, deadline: deadline) {
        return .failure(failure)
      }
      return box.get() ?? .failure(.missingFolder)
    }
  }

  /// Replaces one existing vault file when `expectedSHA256` matches the current
  /// bytes, then confirms the commit with a coordinated re-read.
  ///
  /// The write is `FileManager.replaceItemAt` on the URL passed into an
  /// `NSFileCoordinator` claim with `.forReplacing`. A mismatch, a dropped
  /// provider commit, or any failed open leaves the source bytes in place.
  /// The local re-read confirms local bytes only, not remote sync completion on iCloud.
  func commit(
    relativePath: String,
    contents: Data,
    expectedSHA256: String,
    root: URL? = nil,
    timeout: Duration = .seconds(30),
    faults: (any CommitFaultInjecting)? = nil
  ) async -> VaultCommitResult {
    let armed = activeFaults(faults)
    return await exclusively(cancelled: .failure(.cancelled)) {
      if let root, !self.isOpen(root: root) { return .failure(.missingFolder) }
      return await self.commitLocked(
        relativePath: relativePath,
        contents: contents,
        expectedSHA256: expectedSHA256,
        timeout: timeout,
        faults: armed,
        createIfAbsent: false
      )
    }
  }

  /// Creates one vault file. A file that is already there is left unchanged.
  func create(
    relativePath: String,
    contents: Data,
    root: URL? = nil,
    timeout: Duration = .seconds(30),
    faults: (any CommitFaultInjecting)? = nil
  ) async -> VaultCommitResult {
    let armed = activeFaults(faults)
    return await exclusively(cancelled: .failure(.cancelled)) {
      if let root, !self.isOpen(root: root) { return .failure(.missingFolder) }
      return await self.commitLocked(
        relativePath: relativePath,
        contents: contents,
        expectedSHA256: "",
        timeout: timeout,
        faults: armed,
        createIfAbsent: true
      )
    }
  }

  /// Release builds drop the hook. A nil hook does not change the commit.
  private func activeFaults(
    _ faults: (any CommitFaultInjecting)?
  ) -> (any CommitFaultInjecting)? {
    #if DEBUG
      return faults
    #else
      _ = faults
      return nil
    #endif
  }

  static func defaultInternalVaultURL(fileManager: FileManager = .default) -> URL {
    #if DEBUG && targetEnvironment(simulator)
      if let run = SimulatorRun.simulatorRunRoot {
        return run.appending(path: "vault", directoryHint: .isDirectory)
      }
    #endif
    let base = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
    let root = base ?? fileManager.temporaryDirectory
    return root.appending(path: "Syntax/InternalVault", directoryHint: .isDirectory)
  }

  private func readLocked(relativePath: String, timeout: Duration) async -> VaultReadResult {
    guard let opened else {
      return .failure(.missingFolder)
    }
    let deadline = deadline(timeout)
    if let stop = stopKind(deadline) {
      return .failure(stop)
    }
    guard let url = fileURL(root: opened.session.root, relativePath: relativePath) else {
      return .failure(.missingFolder)
    }
    return await readBytes(at: url, deadline: deadline).map { ($0, FileDigest.sha256($0)) }
  }

  private func commitLocked(
    relativePath: String,
    contents: Data,
    expectedSHA256: String,
    timeout: Duration,
    faults: (any CommitFaultInjecting)? = nil,
    createIfAbsent: Bool = false
  ) async -> VaultCommitResult {
    guard let opened else {
      return .failure(.missingFolder)
    }
    if !opened.session.writable {
      return .failure(.readOnlyProvider)
    }
    let deadline = deadline(timeout)
    if let stop = stopKind(deadline) {
      return .failure(stop)
    }
    guard let url = fileURL(root: opened.session.root, relativePath: relativePath) else {
      return .failure(.missingFolder)
    }
    if createIfAbsent {
      let root = opened.session.root.standardizedFileURL
      guard VaultDirectory.isDirectory(root) else { return .failure(.missingFolder) }
      let parent = url.deletingLastPathComponent().standardizedFileURL
      if parent.path != root.path, !VaultDirectory.isDirectory(parent) {
        let gate = DeadlineGate(deadline: deadline, clock: clock)
        let made = await VaultDirectory.ensure(parent, coordinator: coordinator, gate: gate)
        if let failure = made.kind ?? coordinationFailure(made.outcome, deadline: deadline) {
          return .failure(failure)
        }
      }
    }
    let tempURL: URL
    do {
      tempURL = try replacementURL(appropriateFor: url)
    } catch let error as NSError {
      return .failure(vaultFailureKind(error))
    }
    defer {
      try? FileManager.default.removeItem(at: tempURL.deletingLastPathComponent())
    }
    do {
      try contents.write(to: tempURL, options: .atomic)
    } catch let error as NSError {
      return .failure(vaultFailureKind(error))
    }
    let gate = DeadlineGate(deadline: deadline, clock: clock)
    let box = VaultCaptureBox<ReplaceCapture>()
    let crashed = VaultCaptureBox<CommitFault>()
    let fileWriter = self.fileWriter
    let outcome = await coordinator.coordinate(.replace(url), gate: gate) { coordinatedURL in
      if gate.hasExpired() {
        box.set(.blocked)
        return
      }
      do {
        try Task.checkCancellation()
      } catch is CancellationError {
        box.set(.cancelled)
        return
      } catch {
        box.set(.failed(.failed))
        return
      }
      let current: Data
      do {
        current = try Data(contentsOf: coordinatedURL)
      } catch let error as NSError {
        if createIfAbsent, fileIsMissing(error) {
          guard gate.allowMutation() else {
            box.set(replaceBlocked())
            return
          }
          if let fault = faults?.fault(at: .beforeFileReplace) {
            crashed.set(fault)
            return
          }
          do {
            let method = try Self.publishNewFile(
              tempURL: tempURL,
              to: coordinatedURL,
              contents: contents,
              writer: fileWriter
            )
            if let fault = faults?.fault(at: .afterFileReplace) {
              crashed.set(fault)
              return
            }
            box.set(.replaced(method))
          } catch let writeError as NSError {
            box.set(.failed(vaultFailureKind(writeError)))
          }
          return
        }
        box.set(.failed(vaultFailureKind(error)))
        return
      }
      if createIfAbsent {
        box.set(.conflict(actualSHA256: FileDigest.sha256(current)))
        return
      }
      let actualSHA256 = FileDigest.sha256(current)
      if actualSHA256 != expectedSHA256 {
        box.set(.conflict(actualSHA256: actualSHA256))
        return
      }
      // SAFETY: Last check before the provider replace. Cancellation and the deadline
      // expire this gate and cancel the NSFileCoordinator claim. Once
      // replaceItemAt has started, that call cannot be rolled back.
      guard gate.allowMutation() else {
        box.set(replaceBlocked())
        return
      }
      if let fault = faults?.fault(at: .beforeFileReplace) {
        crashed.set(fault)
        return
      }
      do {
        let method = try Self.publishReplacement(
          tempURL: tempURL,
          to: coordinatedURL,
          contents: contents,
          writer: fileWriter
        )
        if let fault = faults?.fault(at: .afterFileReplace) {
          crashed.set(fault)
          return
        }
        box.set(.replaced(method))
      } catch let error as NSError {
        box.set(.failed(vaultFailureKind(error)))
      }
    }
    if let fault = crashed.get() {
      return .failure(.interrupted(fault.boundary))
    }
    if case .replaced(let method) = box.get() {
      return await confirmedReplace(method: method, contents: contents, url: url, deadline: deadline)
    }
    if let failure = coordinationFailure(outcome, deadline: deadline) {
      return .failure(failure)
    }
    switch box.get() {
    case .replaced(let method):
      return await confirmedReplace(method: method, contents: contents, url: url, deadline: deadline)
    case .blocked:
      return .failure(.timedOut)
    case .cancelled:
      return .failure(.cancelled)
    case .conflict(let actualSHA256):
      return .failure(.conflict(expectedSHA256: expectedSHA256, actualSHA256: actualSHA256))
    case .failed(let kind):
      return .failure(kind)
    case nil:
      return .failure(.unconfirmed(
        expectedSHA256: FileDigest.sha256(contents),
        actualSHA256: ""
      ))
    }
  }

  private func confirmedReplace(
    method: String, contents: Data, url: URL, deadline: ContinuousClock.Instant
  ) async -> VaultCommitResult {
    let expected = FileDigest.sha256(contents)
    let confirmation = VaultCommitConfirmation(
      sha256: expected, byteCount: contents.count, replaceMethod: method)
    switch await readBytes(at: url, deadline: deadline) {
    case .success(let data):
      guard data == contents else {
        return .failure(.unconfirmed(expectedSHA256: expected, actualSHA256: FileDigest.sha256(data)))
      }
      return .success(confirmation)
    case .failure(.cancelled), .failure(.timedOut):
      // INVARIANT: Publication completed before the caller stopped waiting.
      return .success(confirmation)
    case .failure(let error):
      return .failure(error)
    }
  }

  private func adoptExternal(
    _ url: URL,
    isStale: Bool,
    deadline: ContinuousClock.Instant,
    restoredBookmark: Data? = nil
  ) -> VaultOpenResult {
    if let stop = stopKind(deadline) {
      return .failure(stop)
    }
    guard bookmarks.beginAccess(to: url) else {
      return .failure(.staleBookmark)
    }
    let recoveryKey = persistence.recoveryKey(
      for: Self.externalRecoveryFolderKey(url), restoredBookmark: restoredBookmark)
    var handedOff = false
    defer {
      if !handedOff {
        bookmarks.endAccess(to: url)
      }
    }
    let result = finishExternal(
      url,
      isStale: isStale,
      deadline: deadline
    )
    if case .success(let session) = result {
      adopt(session, recoveryKey: recoveryKey)
      handedOff = true
    }
    return result
  }

  private static func externalRecoveryFolderKey(_ root: URL) -> String {
    let folder = root.resolvingSymlinksInPath().standardizedFileURL
    let values = try? folder.resourceValues(forKeys: [.documentIdentifierKey, .volumeUUIDStringKey])
    let identity: String
    if let volume = values?.volumeUUIDString, let document = values?.documentIdentifier,
      document > 0
    {
      identity = "\(volume)/\(document)"
    } else {
      identity = folder.path
    }
    return "external-" + FileDigest.sha256(Data(identity.utf8))
  }

  private func finishExternal(
    _ url: URL,
    isStale: Bool,
    deadline: ContinuousClock.Instant
  ) -> VaultOpenResult {
    if let stop = stopKind(deadline) {
      return .failure(stop)
    }
    if isStale {
      switch bookmarks.issueBookmark(for: url) {
      case .success(let data): persistence.store(data)
      case .failure(.readOnlyProvider): break
      case .failure(let error): return .failure(error)
      }
    }
    if let stop = stopKind(deadline) {
      return .failure(stop)
    }
    switch bookmarks.kind(of: url) {
    case .missing:
      return .failure(.missingFolder)
    case .readOnlyDirectory:
      return finishReadOnly(url, deadline: deadline)
    case .writableDirectory:
      return finishWritable(url, deadline: deadline)
    }
  }

  private func finishReadOnly(
    _ url: URL,
    deadline: ContinuousClock.Instant
  ) -> VaultOpenResult {
    if let stop = stopKind(deadline) {
      return .failure(stop)
    }
    switch bookmarks.issueBookmark(for: url) {
    case .success(let data):
      persistence.store(data)
    case .failure(.staleBookmark), .failure(.readOnlyProvider): break
    case .failure(let error): return .failure(error)
    }
    if let stop = stopKind(deadline) {
      return .failure(stop)
    }
    let session = VaultSession(kind: .externalSecurityScoped, root: url, writable: false)
    return .success(session)
  }

  private func finishWritable(
    _ url: URL,
    deadline: ContinuousClock.Instant
  ) -> VaultOpenResult {
    if let stop = stopKind(deadline) {
      return .failure(stop)
    }
    switch bookmarks.issueBookmark(for: url) {
    case .success(let data):
      persistence.store(data)
    case .failure(.readOnlyProvider): return finishReadOnly(url, deadline: deadline)
    case .failure(let error): return .failure(error)
    }
    if let stop = stopKind(deadline) {
      return .failure(stop)
    }
    let session = VaultSession(kind: .externalSecurityScoped, root: url, writable: true)
    return .success(session)
  }

  func adopt(_ session: VaultSession, recoveryKey: String = "internal") {
    opened = OpenedVault(session: session, recoveryKey: recoveryKey)
    if session.kind == .externalSecurityScoped {
      let bookmarks = self.bookmarks
      let root = session.root
      scope.hold {
        bookmarks.endAccess(to: root)
      }
    } else {
      scope.release()
    }
  }

  private func readBytes(
    at url: URL,
    deadline: ContinuousClock.Instant
  ) async -> ReadCapture {
    if expired(deadline) {
      return .failure(.timedOut)
    }
    let gate = DeadlineGate(deadline: deadline, clock: clock)
    let box = VaultCaptureBox<ReadCapture>()
    let outcome = await coordinator.coordinate(.read(url), gate: gate) { coordinatedURL in
      if gate.hasExpired() {
        box.set(.failure(.timedOut))
        return
      }
      do {
        box.set(.success(try Data(contentsOf: coordinatedURL)))
      } catch let error as NSError {
        box.set(.failure(vaultFailureKind(error)))
      }
    }
    if let failure = coordinationFailure(outcome, deadline: deadline) {
      return .failure(failure)
    }
    return box.get() ?? .failure(.missingFolder)
  }

  private func coordinationFailure(
    _ outcome: VaultCoordinationOutcome,
    deadline: ContinuousClock.Instant
  ) -> VaultError? {
    if let stop = stopKind(deadline) {
      return stop
    }
    if case .failure(let error) = outcome { return error }
    return nil
  }

  private func fileURL(root: URL, relativePath: String) -> URL? {
    let parts = relativePath.split(separator: "/", omittingEmptySubsequences: false)
    if parts.isEmpty || parts.contains("..") || parts.contains(where: { $0.isEmpty }) {
      return nil
    }
    let rootURL = root.standardizedFileURL
    let url = rootURL.appending(path: relativePath).standardizedFileURL
    let rootPath = rootURL.path
    let prefix = rootPath.hasSuffix("/") ? rootPath : rootPath + "/"
    guard url.path.hasPrefix(prefix) else {
      return nil
    }
    return url
  }

  private func deadline(_ timeout: Duration) -> ContinuousClock.Instant {
    clock.now().advanced(by: timeout)
  }

  private func expired(_ deadline: ContinuousClock.Instant) -> Bool {
    clock.now() >= deadline
  }

  private func stopKind(_ deadline: ContinuousClock.Instant) -> VaultError? {
    do {
      try Task.checkCancellation()
    } catch is CancellationError {
      return .cancelled
    } catch {
      return .failed
    }
    if expired(deadline) {
      return .timedOut
    }
    return nil
  }

  private func replacementURL(appropriateFor target: URL) throws -> URL {
    if let directory = try? fileWriter.itemReplacementDirectory(for: target) {
      return directory.appending(path: "replacement")
    }
    let directory = FileManager.default.temporaryDirectory.appending(
      path: "syntax-replace-\(UUID().uuidString)",
      directoryHint: .isDirectory
    )
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    return directory.appending(path: "replacement")
  }

  private static func publishReplacement(
    tempURL: URL,
    to coordinatedURL: URL,
    contents: Data,
    writer: any VaultFileWriting
  ) throws -> String {
    do {
      try writer.replaceItem(at: coordinatedURL, with: tempURL)
      return "FileManager.replaceItemAt"
    } catch {
      try writer.writeAtomic(contents, to: coordinatedURL)
      return "Data.write(.atomic)"
    }
  }

  private static func publishNewFile(
    tempURL: URL,
    to coordinatedURL: URL,
    contents: Data,
    writer: any VaultFileWriting
  ) throws -> String {
    do {
      try writer.copyItem(at: tempURL, to: coordinatedURL)
      return "FileManager.copyItem"
    } catch {
      try writer.writeAtomic(contents, to: coordinatedURL)
      return "Data.write(.atomic)"
    }
  }

  static func folderIsReadOnly(_ url: URL) -> Bool {
    var fresh = url
    fresh.removeAllCachedResourceValues()
    let values = try? fresh.resourceValues(forKeys: [.isWritableKey, .volumeIsReadOnlyKey])
    return values?.volumeIsReadOnly == true || values?.isWritable == false
  }

  func exclusively<T>(cancelled: T, _ body: () async -> T) async -> T {
    guard !Task.isCancelled else { return cancelled }
    if busy {
      let id = UUID()
      let acquired = await withTaskCancellationHandler {
        await withCheckedContinuation { continuation in
          waiters.append((id, continuation))
        }
      } onCancel: {
        Task { await self.cancelWaiter(id) }
      }
      guard acquired else { return cancelled }
    } else {
      busy = true
    }
    defer {
      if waiters.isEmpty {
        busy = false
      } else {
        waiters.removeFirst().continuation.resume(returning: true)
      }
    }
    guard !Task.isCancelled else { return cancelled }
    return await body()
  }

  private func exclusivelyUncancellable<T>(_ body: () async -> T) async -> T {
    if busy {
      let id = UUID()
      _ = await withCheckedContinuation { continuation in
        waiters.append((id, continuation))
      }
    } else {
      busy = true
    }
    defer {
      if waiters.isEmpty {
        busy = false
      } else {
        waiters.removeFirst().continuation.resume(returning: true)
      }
    }
    return await body()
  }

  var queuedCount: Int { waiters.count }

  private func cancelWaiter(_ id: UUID) {
    guard let index = waiters.firstIndex(where: { $0.id == id }) else { return }
    waiters.remove(at: index).continuation.resume(returning: false)
  }

}

enum VaultPickerSelection: Equatable, Sendable {
  case selected(URL)
  case cancelled
}

struct VaultSession: Equatable, Sendable {
  enum Kind: Equatable, Sendable {
    case internalContainer
    case externalSecurityScoped
  }

  let kind: Kind
  let root: URL
  let writable: Bool
}

typealias VaultOpenResult = Result<VaultSession, VaultError>
typealias VaultReadResult = Result<(data: Data, sha256: String), VaultError>
typealias VaultInspectResult = Result<VaultSummary, VaultError>

struct VaultCommitConfirmation: Equatable, Sendable {
  /// SHA-256 of the bytes returned by the coordinated re-read.
  let sha256: String
  let byteCount: Int
  /// Method that published the bytes inside the coordinated claim.
  ///
  /// A matching re-read confirms local bytes only, not remote sync completion.
  let replaceMethod: String
}

typealias VaultCommitResult = Result<VaultCommitConfirmation, VaultError>

private enum VaultBookmarkKey {
  static let selected = "selectedVaultBookmark"
}

protocol VaultClock: Sendable {
  func now() -> ContinuousClock.Instant
}

struct SystemVaultClock: VaultClock {
  func now() -> ContinuousClock.Instant {
    ContinuousClock().now
  }
}

protocol VaultBookmarkPersistence: Sendable {
  func load() -> Data?
  func store(_ data: Data)
  func clear()
  func recoveryKey(for folderKey: String, restoredBookmark: Data?) -> String
}

extension VaultBookmarkPersistence {
  func recoveryKey(for folderKey: String, restoredBookmark: Data?) -> String { folderKey }
}

struct UserDefaultsVaultBookmarkPersistence: @unchecked Sendable, VaultBookmarkPersistence {
  var defaults: UserDefaults = .standard
  var key: String = VaultBookmarkKey.selected

  func load() -> Data? {
    defaults.data(forKey: key)
  }

  func store(_ data: Data) {
    defaults.set(data, forKey: key)
  }

  func clear() {
    defaults.removeObject(forKey: key)
  }

  func recoveryKey(for folderKey: String, restoredBookmark: Data?) -> String {
    let entry = "\(key).recovery.\(folderKey)"
    if let stored = defaults.string(forKey: entry) { return stored }
    let stableKey = restoredBookmark.map { "external-" + FileDigest.sha256($0) } ?? folderKey
    defaults.set(stableKey, forKey: entry)
    return stableKey
  }
}

typealias VaultBookmarkIssue = Result<Data, VaultError>
typealias VaultBookmarkResolution = Result<(url: URL, isStale: Bool), VaultError>

enum VaultFolderKind: Equatable, Sendable {
  case writableDirectory
  case readOnlyDirectory
  case missing
}

protocol VaultBookmarkClient: Sendable {
  func issueBookmark(for url: URL) -> VaultBookmarkIssue
  func resolve(_ data: Data) -> VaultBookmarkResolution
  func beginAccess(to url: URL) -> Bool
  func endAccess(to url: URL)
  func kind(of url: URL) -> VaultFolderKind
}

/// iOS persists a file-picker URL with `bookmarkData()`.
/// `URL.BookmarkCreationOptions.withSecurityScope` is not in the iOS SDK.
struct SecurityScopedBookmarkClient: VaultBookmarkClient {
  func issueBookmark(for url: URL) -> VaultBookmarkIssue {
    do {
      return .success(try url.bookmarkData())
    } catch let error as NSError {
      return .failure(vaultFailureKind(error))
    }
  }

  func resolve(_ data: Data) -> VaultBookmarkResolution {
    var isStale = false
    do {
      let url = try URL(resolvingBookmarkData: data, bookmarkDataIsStale: &isStale)
      return .success((url, isStale))
    } catch let error as NSError {
      return .failure(vaultFailureKind(error))
    }
  }

  func beginAccess(to url: URL) -> Bool {
    LocalVaultFolder.grantsAccess(url, securityScoped: url.startAccessingSecurityScopedResource())
  }

  func endAccess(to url: URL) {
    url.stopAccessingSecurityScopedResource()
  }

  func kind(of url: URL) -> VaultFolderKind {
    var isDirectory: ObjCBool = false
    let exists = FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory)
    guard exists, isDirectory.boolValue else {
      return .missing
    }
    if VaultStore.folderIsReadOnly(url) {
      return .readOnlyDirectory
    }
    return .writableDirectory
  }


}

enum VaultClaim: Sendable {
  case read(URL)
  case replace(URL)

  var url: URL {
    switch self {
    case .read(let url), .replace(let url):
      return url
    }
  }
}

typealias VaultCoordinationOutcome = Result<Void, VaultError>

protocol VaultMutationGate: Sendable {
  func expire()
  func hasExpired() -> Bool
  func allowMutation() -> Bool
  func remainingSeconds() -> Double
}

protocol VaultFileWriting: Sendable {
  func itemReplacementDirectory(for target: URL) throws -> URL
  func replaceItem(at destination: URL, with source: URL) throws
  func copyItem(at source: URL, to destination: URL) throws
  func writeAtomic(_ data: Data, to destination: URL) throws
}

struct SystemVaultFileWriter: VaultFileWriting {
  func itemReplacementDirectory(for target: URL) throws -> URL {
    try FileManager.default.url(
      for: .itemReplacementDirectory,
      in: .userDomainMask,
      appropriateFor: target,
      create: true
    )
  }

  func replaceItem(at destination: URL, with source: URL) throws {
    _ = try FileManager.default.replaceItemAt(
      destination,
      withItemAt: source,
      backupItemName: nil,
      options: []
    )
  }

  func copyItem(at source: URL, to destination: URL) throws {
    try FileManager.default.copyItem(at: source, to: destination)
  }

  func writeAtomic(_ data: Data, to destination: URL) throws {
    try data.write(to: destination, options: .atomic)
  }
}

protocol VaultFileCoordinating: Sendable {
  func coordinate(
    _ claim: VaultClaim,
    gate: any VaultMutationGate,
    accessor: @escaping @Sendable (URL) -> Void
  ) async -> VaultCoordinationOutcome
}

struct SystemVaultFileCoordinator: VaultFileCoordinating {
  static let work = DispatchQueue(label: "com.yuanjiasu.syntax.vault", attributes: .concurrent)
  static let timer = DispatchQueue(label: "com.yuanjiasu.syntax.vault-timer")

  func coordinate(
    _ claim: VaultClaim,
    gate: any VaultMutationGate,
    accessor: @escaping @Sendable (URL) -> Void
  ) async -> VaultCoordinationOutcome {
    if gate.hasExpired() {
      return .failure(.timedOut)
    }
    do {
      try Task.checkCancellation()
    } catch is CancellationError {
      return .failure(.cancelled)
    } catch {
      return .failure(.failed)
    }
    let holder = VaultCoordinatorBox()
    return await withTaskCancellationHandler {
      await withCheckedContinuation { continuation in
        let once = VaultResumeOnce(continuation)
        Self.work.async {
          let coordinator = NSFileCoordinator()
          holder.store(coordinator)
          let outcome = Self.perform(
            coordinator,
            claim,
            gate: gate,
            accessor: accessor
          )
          holder.clear()
          if gate.hasExpired() {
            once.resume(.failure(.timedOut))
          } else {
            once.resume(outcome)
          }
        }
        let delay = gate.remainingSeconds()
        let cancelCoordinator = {
          gate.expire()
          holder.cancel()
        }
        if delay <= 0 {
          Self.timer.async {
            cancelCoordinator()
          }
        } else {
          Self.timer.asyncAfter(deadline: .now() + delay) {
            cancelCoordinator()
          }
        }
      }
    } onCancel: {
      gate.expire()
      holder.cancel()
    }
  }

  private static func perform(
    _ coordinator: NSFileCoordinator,
    _ claim: VaultClaim,
    gate: any VaultMutationGate,
    accessor: @escaping @Sendable (URL) -> Void
  ) -> VaultCoordinationOutcome {
    if gate.hasExpired() {
      return .failure(.timedOut)
    }
    var coordinationError: NSError?
    switch claim {
    case .read(let url):
      coordinator.coordinate(
        readingItemAt: url,
        options: .withoutChanges,
        error: &coordinationError
      ) { newURL in
        if gate.hasExpired() {
          return
        }
        accessor(newURL)
      }
    case .replace(let url):
      coordinator.coordinate(
        writingItemAt: url,
        options: .forReplacing,
        error: &coordinationError
      ) { newURL in
        guard gate.allowMutation() else {
          return
        }
        accessor(newURL)
      }
    }
    if let coordinationError {
      return .failure(vaultFailureKind(coordinationError))
    }
    if gate.hasExpired() {
      return .failure(.timedOut)
    }
    return .success(())
  }


}

enum VaultError: Error, Equatable, Sendable {
  case conflict(expectedSHA256: String, actualSHA256: String)
  case unconfirmed(expectedSHA256: String, actualSHA256: String)
  case interrupted(CommitFaultBoundary)
  case cancelled
  case staleBookmark
  case missingFolder
  case readOnlyProvider
  case timedOut
  case failed
}

private typealias ReadCapture = Result<Data, VaultError>

private enum ReplaceCapture: Sendable {
  case replaced(String)
  case blocked
  case cancelled
  case conflict(actualSHA256: String)
  case failed(VaultError)
}

private struct OpenedVault {
  let session: VaultSession
  let recoveryKey: String
}

private func replaceBlocked() -> ReplaceCapture {
  do {
    try Task.checkCancellation()
  } catch is CancellationError {
    return .cancelled
  } catch {
    return .failed(.failed)
  }
  return .blocked
}

private func fileIsMissing(_ error: NSError) -> Bool {
  if error.domain == NSPOSIXErrorDomain, error.code == Int(ENOENT) {
    return true
  }
  let code = CocoaError.Code(rawValue: error.code)
  return code == .fileReadNoSuchFile || code == .fileNoSuchFile
}

func vaultFailureKind(_ error: NSError) -> VaultError {
  let kind = classifyVaultFailure(error)
  if kind != .cancelled {
    SyntaxLog.failure(SyntaxLog.vault, "Vault file operation", error)
  }
  return kind
}

private func classifyVaultFailure(_ error: NSError) -> VaultError {
  if error.code == NSUserCancelledError || error.code == NSURLErrorCancelled {
    return .cancelled
  }
  if error.domain == NSPOSIXErrorDomain {
    switch error.code {
    case Int(ENOENT):
      return .missingFolder
    case Int(EACCES), Int(EPERM), Int(EROFS):
      return .readOnlyProvider
    case Int(ETIMEDOUT):
      return .timedOut
    case Int(ECANCELED):
      return .cancelled
    default:
      return .failed
    }
  }
  let code = CocoaError.Code(rawValue: error.code)
  if code == .fileReadNoSuchFile || code == .fileNoSuchFile {
    return .missingFolder
  }
  if code == .fileReadCorruptFile {
    return .staleBookmark
  }
  if code == .fileReadNoPermission || code == .fileWriteNoPermission
    || code == .fileWriteVolumeReadOnly
  {
    return .readOnlyProvider
  }
  if let underlying = error.userInfo[NSUnderlyingErrorKey] as? NSError, underlying !== error {
    return classifyVaultFailure(underlying)
  }
  return .failed
}

private final class DeadlineGate: VaultMutationGate, @unchecked Sendable {
  private let lock = NSLock()
  private var expired = false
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
    do {
      try Task.checkCancellation()
    } catch is CancellationError {
      expire()
      return false
    } catch {
      expire()
      return false
    }
    return !hasExpired()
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

private final class SecurityScope: @unchecked Sendable {
  private let lock = NSLock()
  private var stop: (@Sendable () -> Void)?

  func hold(_ stop: @escaping @Sendable () -> Void) {
    let previous = exchange(stop)
    previous?()
  }

  func release() {
    let previous = exchange(nil)
    previous?()
  }

  deinit {
    release()
  }

  private func exchange(_ stop: (@Sendable () -> Void)?) -> (@Sendable () -> Void)? {
    lock.lock()
    defer { lock.unlock() }
    let previous = self.stop
    self.stop = stop
    return previous
  }
}
