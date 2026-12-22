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
  private var waiters: [CheckedContinuation<Void, Never>] = []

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
    await exclusively {
      self.opened = nil
      self.scope.release()
    }
  }

  /// Creates the app-container vault. This is the only path that creates one.
  func openInternal(timeout: Duration = .seconds(30)) async -> VaultOpenResult {
    await exclusively {
      let deadline = self.deadline(timeout)
      if let stop = self.stopKind(deadline) {
        return self.openFailure(stop)
      }
      let url = self.internalVaultURL
      do {
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
      } catch let error as NSError {
        return self.openFailure(vaultFailureKind(error))
      }
      if self.expired(deadline) {
        return .timedOut
      }
      let readOnly = Self.folderIsReadOnly(url)
      let session = VaultSession(
        kind: .internalContainer,
        root: url,
        writable: !readOnly
      )
      self.adopt(session)
      if readOnly {
        return .readOnlyProvider(session)
      }
      return .opened(session)
    }
  }

  /// Opens a folder from the system file picker. Cancellation, a stale grant,
  /// a missing folder, a read-only provider, and a timeout do not create a vault.
  func openExternal(
    _ selection: VaultPickerSelection,
    timeout: Duration = .seconds(30)
  ) async -> VaultOpenResult {
    await exclusively {
      let deadline = self.deadline(timeout)
      if let stop = self.stopKind(deadline) {
        return self.openFailure(stop)
      }
      switch selection {
      case .cancelled:
        return .cancelled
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
    await exclusively {
      if self.ignoreSavedRestore {
        return nil
      }
      let deadline = self.deadline(timeout)
      if let stop = self.stopKind(deadline) {
        return self.openFailure(stop)
      }
      guard let data = self.persistence.load() else {
        return nil
      }
      let resolution = self.bookmarks.resolve(data)
      if self.ignoreSavedRestore {
        return nil
      }
      if self.expired(deadline) {
        return .timedOut
      }
      switch resolution {
      case .cancelled:
        return .cancelled
      case .staleBookmark:
        return .staleBookmark
      case .missingFolder:
        return .missingFolder
      case .timedOut:
        return .timedOut
      case .failed:
        return .failed
      case .readOnlyProvider(let url):
        return self.adoptExternal(
          url,
          isStale: false,
          deadline: deadline,
          forceReadOnly: true,
          restoredBookmark: data
        )
      case .resolved(let url, _) where DefaultVaultFolder.isAppOwned(url):
        self.persistence.clear()
        return self.adoptContainer(url)
      case .resolved(let url, let isStale):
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
    await exclusively {
      if let root, !self.isOpen(root: root) { return .missingFolder }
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
    await exclusively {
      guard let opened = self.opened else {
        return .missingFolder
      }
      let deadline = self.deadline(timeout)
      if let stop = self.stopKind(deadline) {
        return self.inspectFailure(stop)
      }
      let box = VaultCaptureBox<VaultInspectResult>()
      let outcome = await self.coordinator.coordinate(
        .read(opened.session.root),
        gate: DeadlineGate(deadline: deadline, clock: self.clock)
      ) { url in
        do {
          box.set(.summary(try VaultScanner.inspect(url, workoutCount: workoutCount)))
        } catch let error as NSError {
          box.set(inspectResult(vaultFailureKind(error)))
        }
      }
      if let failure = self.coordinationFailure(outcome, deadline: deadline) {
        return self.inspectFailure(failure)
      }
      return box.get() ?? .missingFolder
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
    return await exclusively {
      if let root, !self.isOpen(root: root) { return .missingFolder }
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
    return await exclusively {
      if let root, !self.isOpen(root: root) { return .missingFolder }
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
      if let run = SnapshotLaunch.simulatorRunRoot {
        return run.appending(path: "vault", directoryHint: .isDirectory)
      }
    #endif
    let base = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
    let root = base ?? fileManager.temporaryDirectory
    return root.appending(path: "Syntax/InternalVault", directoryHint: .isDirectory)
  }

  private func readLocked(relativePath: String, timeout: Duration) async -> VaultReadResult {
    guard let opened else {
      return .missingFolder
    }
    let deadline = deadline(timeout)
    if let stop = stopKind(deadline) {
      return readFailure(stop)
    }
    guard let url = fileURL(root: opened.session.root, relativePath: relativePath) else {
      return .missingFolder
    }
    return readFailure(await readBytes(at: url, deadline: deadline))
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
      return .missingFolder
    }
    if !opened.session.writable {
      return .readOnlyProvider
    }
    let deadline = deadline(timeout)
    if let stop = stopKind(deadline) {
      return commitFailure(stop)
    }
    guard let url = fileURL(root: opened.session.root, relativePath: relativePath) else {
      return .missingFolder
    }
    if createIfAbsent {
      let root = opened.session.root.standardizedFileURL
      guard VaultDirectory.isDirectory(root) else { return .missingFolder }
      let parent = url.deletingLastPathComponent().standardizedFileURL
      // A missing root stays missing. Only a folder under that root is created.
      if parent.path != root.path, !VaultDirectory.isDirectory(parent) {
        let gate = DeadlineGate(deadline: deadline, clock: clock)
        let made = await VaultDirectory.ensure(parent, coordinator: coordinator, gate: gate)
        if let failure = made.kind ?? coordinationFailure(made.outcome, deadline: deadline) {
          return commitFailure(failure)
        }
      }
    }
    let tempURL: URL
    do {
      tempURL = try replacementURL(appropriateFor: url)
    } catch let error as NSError {
      return commitFailure(vaultFailureKind(error))
    }
    defer {
      try? FileManager.default.removeItem(at: tempURL.deletingLastPathComponent())
    }
    do {
      try contents.write(to: tempURL, options: .atomic)
    } catch let error as NSError {
      return commitFailure(vaultFailureKind(error))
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
            try Self.publishNewFile(
              tempURL: tempURL,
              to: coordinatedURL,
              contents: contents,
              writer: fileWriter
            )
            if let fault = faults?.fault(at: .afterFileReplace) {
              crashed.set(fault)
              return
            }
            box.set(.replaced)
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
      // Last check before the provider replace. Cancellation and the deadline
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
        try Self.publishReplacement(
          tempURL: tempURL,
          to: coordinatedURL,
          contents: contents,
          writer: fileWriter
        )
        if let fault = faults?.fault(at: .afterFileReplace) {
          crashed.set(fault)
          return
        }
        box.set(.replaced)
      } catch let error as NSError {
        box.set(.failed(vaultFailureKind(error)))
      }
    }
    if let fault = crashed.get() {
      return .interrupted(fault.boundary)
    }
    if case .replaced = box.get() {
      return await confirmedReplace(contents: contents, url: url, deadline: deadline)
    }
    if let failure = coordinationFailure(outcome, deadline: deadline) {
      return commitFailure(failure)
    }
    switch box.get() {
    case .replaced:
      return await confirmedReplace(contents: contents, url: url, deadline: deadline)
    case .blocked:
      return .timedOut
    case .cancelled:
      return .cancelled
    case .conflict(let actualSHA256):
      return .conflict(expectedSHA256: expectedSHA256, actualSHA256: actualSHA256)
    case .failed(let kind):
      return commitFailure(kind)
    case nil:
      return .unconfirmed(
        expectedSHA256: FileDigest.sha256(contents),
        actualSHA256: ""
      )
    }
  }

  /// `replaceItemAt` already published the new bytes. Cancellation or a timeout
  /// after that point does not hide the success.
  private func confirmedReplace(
    contents: Data,
    url: URL,
    deadline: ContinuousClock.Instant
  ) async -> VaultCommitResult {
    let payloadSHA256 = FileDigest.sha256(contents)
    let confirmation = VaultCommitConfirmation(
      sha256: payloadSHA256,
      byteCount: contents.count,
      replaceMethod: VaultBytes.replaceMethod
    )
    switch await readBytes(at: url, deadline: deadline) {
    case .bytes(let data):
      let digest = FileDigest.sha256(data)
      if data == contents, digest == payloadSHA256 {
        return .confirmed(
          VaultCommitConfirmation(
            sha256: digest,
            byteCount: data.count,
            replaceMethod: VaultBytes.replaceMethod
          )
        )
      }
      return .unconfirmed(expectedSHA256: payloadSHA256, actualSHA256: digest)
    case .cancelled, .timedOut, .staleBookmark, .missingFolder, .readOnlyProvider, .failed:
      return .confirmed(confirmation)
    }
  }

  private func adoptExternal(
    _ url: URL,
    isStale: Bool,
    deadline: ContinuousClock.Instant,
    forceReadOnly: Bool = false,
    restoredBookmark: Data? = nil
  ) -> VaultOpenResult {
    if let stop = stopKind(deadline) {
      return openFailure(stop)
    }
    guard bookmarks.beginAccess(to: url) else {
      return .staleBookmark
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
      deadline: deadline,
      forceReadOnly: forceReadOnly
    )
    switch result {
    case .opened(let session), .readOnlyProvider(let session):
      adopt(session, recoveryKey: recoveryKey)
      handedOff = true
    case .cancelled, .staleBookmark, .missingFolder, .timedOut, .failed:
      break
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
    deadline: ContinuousClock.Instant,
    forceReadOnly: Bool
  ) -> VaultOpenResult {
    if let stop = stopKind(deadline) {
      return openFailure(stop)
    }
    if isStale {
      switch refreshBookmark(for: url) {
      case .refreshed:
        break
      case .stop(let result):
        return result
      }
    }
    if let stop = stopKind(deadline) {
      return openFailure(stop)
    }
    if forceReadOnly {
      return finishReadOnly(url, deadline: deadline)
    }
    switch bookmarks.kind(of: url) {
    case .missing:
      return .missingFolder
    case .readOnlyDirectory:
      return finishReadOnly(url, deadline: deadline)
    case .writableDirectory:
      return finishWritable(url, deadline: deadline)
    }
  }

  private enum RefreshStop {
    case refreshed
    case stop(VaultOpenResult)
  }

  private func refreshBookmark(for url: URL) -> RefreshStop {
    switch bookmarks.issueBookmark(for: url) {
    case .issued(let data):
      persistence.store(data)
      return .refreshed
    case .cancelled:
      return .stop(.cancelled)
    case .staleBookmark:
      return .stop(.staleBookmark)
    case .missingFolder:
      return .stop(.missingFolder)
    case .readOnlyProvider:
      return .refreshed
    case .timedOut:
      return .stop(.timedOut)
    case .failed:
      return .stop(.failed)
    }
  }

  private func finishReadOnly(
    _ url: URL,
    deadline: ContinuousClock.Instant
  ) -> VaultOpenResult {
    if let stop = stopKind(deadline) {
      return openFailure(stop)
    }
    switch bookmarks.issueBookmark(for: url) {
    case .issued(let data):
      persistence.store(data)
    case .cancelled:
      return .cancelled
    case .timedOut:
      return .timedOut
    case .missingFolder:
      return .missingFolder
    case .failed:
      return .failed
    case .staleBookmark, .readOnlyProvider:
      break
    }
    if let stop = stopKind(deadline) {
      return openFailure(stop)
    }
    let session = VaultSession(kind: .externalSecurityScoped, root: url, writable: false)
    return .readOnlyProvider(session)
  }

  private func finishWritable(
    _ url: URL,
    deadline: ContinuousClock.Instant
  ) -> VaultOpenResult {
    if let stop = stopKind(deadline) {
      return openFailure(stop)
    }
    switch bookmarks.issueBookmark(for: url) {
    case .issued(let data):
      persistence.store(data)
    case .cancelled:
      return .cancelled
    case .staleBookmark:
      return .staleBookmark
    case .missingFolder:
      return .missingFolder
    case .readOnlyProvider:
      return finishReadOnly(url, deadline: deadline)
    case .timedOut:
      return .timedOut
    case .failed:
      return .failed
    }
    if let stop = stopKind(deadline) {
      return openFailure(stop)
    }
    let session = VaultSession(kind: .externalSecurityScoped, root: url, writable: true)
    return .opened(session)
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
      return .timedOut
    }
    let gate = DeadlineGate(deadline: deadline, clock: clock)
    let box = VaultCaptureBox<ReadCapture>()
    let outcome = await coordinator.coordinate(.read(url), gate: gate) { coordinatedURL in
      if gate.hasExpired() {
        box.set(.timedOut)
        return
      }
      do {
        box.set(.bytes(try Data(contentsOf: coordinatedURL)))
      } catch let error as NSError {
        box.set(readCapture(for: vaultFailureKind(error)))
      }
    }
    if let failure = coordinationFailure(outcome, deadline: deadline) {
      return readCapture(for: failure)
    }
    return box.get() ?? .missingFolder
  }

  private func coordinationFailure(
    _ outcome: VaultCoordinationOutcome,
    deadline: ContinuousClock.Instant
  ) -> VaultFailureKind? {
    if let stop = stopKind(deadline) {
      return stop
    }
    switch outcome {
    case .completed:
      return nil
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

  private func openFailure(_ kind: VaultFailureKind) -> VaultOpenResult {
    switch kind {
    case .cancelled:
      return .cancelled
    case .staleBookmark:
      return .staleBookmark
    case .missingFolder:
      return .missingFolder
    case .readOnlyProvider:
      return .missingFolder
    case .timedOut:
      return .timedOut
    case .failed:
      return .failed
    }
  }

  private func readFailure(_ capture: ReadCapture) -> VaultReadResult {
    switch capture {
    case .bytes(let data):
      return .data(data, sha256: FileDigest.sha256(data))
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

  private func readFailure(_ kind: VaultFailureKind) -> VaultReadResult {
    readFailure(readCapture(for: kind))
  }

  private func stopKind(_ deadline: ContinuousClock.Instant) -> VaultFailureKind? {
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
  ) throws {
    do {
      try writer.replaceItem(at: coordinatedURL, with: tempURL)
    } catch {
      try writer.writeAtomic(contents, to: coordinatedURL)
    }
  }

  private static func publishNewFile(
    tempURL: URL,
    to coordinatedURL: URL,
    contents: Data,
    writer: any VaultFileWriting
  ) throws {
    do {
      try writer.copyItem(at: tempURL, to: coordinatedURL)
    } catch {
      try writer.writeAtomic(contents, to: coordinatedURL)
    }
  }

  private func inspectFailure(_ kind: VaultFailureKind) -> VaultInspectResult {
    switch kind {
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

  private func commitFailure(_ kind: VaultFailureKind) -> VaultCommitResult {
    switch kind {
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

  static func folderIsReadOnly(_ url: URL) -> Bool {
    var fresh = url
    fresh.removeAllCachedResourceValues()
    let values = try? fresh.resourceValues(forKeys: [.isWritableKey, .volumeIsReadOnlyKey])
    return values?.volumeIsReadOnly == true || values?.isWritable == false
  }

  func exclusively<T>(_ body: () async -> T) async -> T {
    await acquire()
    let value = await body()
    release()
    return value
  }
  private func acquire() async {
    if !busy {
      busy = true
      return
    }
    await withCheckedContinuation { continuation in
      waiters.append(continuation)
    }
  }
  private func release() {
    if waiters.isEmpty {
      busy = false
      return
    }
    let next = waiters.removeFirst()
    next.resume()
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

enum VaultOpenResult: Equatable, Sendable {
  case opened(VaultSession)
  case readOnlyProvider(VaultSession)
  case cancelled
  case staleBookmark
  case missingFolder
  case timedOut
  case failed
}

enum VaultReadResult: Equatable, Sendable {
  case data(Data, sha256: String)
  case cancelled
  case staleBookmark
  case missingFolder
  case readOnlyProvider
  case timedOut
  case failed
}

enum VaultInspectResult: Equatable, Sendable {
  case summary(VaultSummary)
  case cancelled
  case staleBookmark
  case missingFolder
  case readOnlyProvider
  case timedOut
  case failed
}

struct VaultCommitConfirmation: Equatable, Sendable {
  /// SHA-256 of the bytes returned by the coordinated re-read.
  let sha256: String
  let byteCount: Int
  /// `FileManager.replaceItemAt` inside a `.forReplacing` claim.
  ///
  /// A matching re-read confirms local bytes only, not remote sync completion.
  let replaceMethod: String
}

enum VaultCommitResult: Equatable, Sendable {
  case confirmed(VaultCommitConfirmation)
  case conflict(expectedSHA256: String, actualSHA256: String)
  case unconfirmed(expectedSHA256: String, actualSHA256: String)
  case cancelled
  case staleBookmark
  case missingFolder
  case readOnlyProvider
  case timedOut
  case failed
  /// Test seam only. A nil hook never produces this, and it is not a save.
  case interrupted(CommitFaultBoundary)
}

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
    // The saved bookmark can still identify a journal entry from before the upgrade.
    let stableKey = restoredBookmark.map { "external-" + FileDigest.sha256($0) } ?? folderKey
    defaults.set(stableKey, forKey: entry)
    return stableKey
  }
}

enum VaultBookmarkIssue: Equatable, Sendable {
  case issued(Data)
  case cancelled
  case staleBookmark
  case missingFolder
  case readOnlyProvider
  case timedOut
  case failed
}

enum VaultBookmarkResolution: Equatable, Sendable {
  case resolved(URL, isStale: Bool)
  case readOnlyProvider(URL)
  case cancelled
  case staleBookmark
  case missingFolder
  case timedOut
  case failed
}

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
      return .issued(try url.bookmarkData())
    } catch let error as NSError {
      return Self.issue(vaultFailureKind(error))
    }
  }

  func resolve(_ data: Data) -> VaultBookmarkResolution {
    var isStale = false
    do {
      let url = try URL(resolvingBookmarkData: data, bookmarkDataIsStale: &isStale)
      return .resolved(url, isStale: isStale)
    } catch let error as NSError {
      return Self.resolution(vaultFailureKind(error))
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

  private static func issue(_ kind: VaultFailureKind) -> VaultBookmarkIssue {
    switch kind {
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

  private static func resolution(_ kind: VaultFailureKind) -> VaultBookmarkResolution {
    switch kind {
    case .cancelled:
      return .cancelled
    case .staleBookmark:
      return .staleBookmark
    case .missingFolder:
      return .missingFolder
    case .readOnlyProvider:
      return .missingFolder
    case .timedOut:
      return .timedOut
    case .failed:
      return .failed
    }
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

enum VaultCoordinationOutcome: Equatable, Sendable {
  case completed
  case cancelled
  case staleBookmark
  case missingFolder
  case readOnlyProvider
  case timedOut
  case failed
}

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
  func coordinate(
    _ claim: VaultClaim,
    gate: any VaultMutationGate,
    accessor: @escaping @Sendable (URL) -> Void
  ) async -> VaultCoordinationOutcome {
    if gate.hasExpired() {
      return .timedOut
    }
    do {
      try Task.checkCancellation()
    } catch is CancellationError {
      return .cancelled
    } catch {
      return .failed
    }
    let holder = VaultCoordinatorBox()
    // Task.cancel expires the gate and cancels the claim, same as the deadline.
    // The continuation stays suspended until perform returns.
    return await withTaskCancellationHandler {
      await withCheckedContinuation { continuation in
        let once = VaultResumeOnce(continuation)
        let work = DispatchQueue(label: "com.yuanjiasu.syntax.vault-file-coordinator")
        let timer = DispatchQueue(label: "com.yuanjiasu.syntax.vault-file-coordinator-timer")
        work.async {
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
            once.resume(.timedOut)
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
          timer.async {
            cancelCoordinator()
          }
        } else {
          timer.asyncAfter(deadline: .now() + delay) {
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
      return .timedOut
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
      return outcome(vaultFailureKind(coordinationError))
    }
    if gate.hasExpired() {
      return .timedOut
    }
    return .completed
  }

  private static func outcome(_ kind: VaultFailureKind) -> VaultCoordinationOutcome {
    switch kind {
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
}

enum VaultFailureKind: Equatable, Sendable {
  case cancelled
  case staleBookmark
  case missingFolder
  case readOnlyProvider
  case timedOut
  case failed
}

private enum ReadCapture: Sendable {
  case bytes(Data)
  case cancelled
  case staleBookmark
  case missingFolder
  case readOnlyProvider
  case timedOut
  case failed
}

private enum ReplaceCapture: Sendable {
  case replaced
  case blocked
  case cancelled
  case conflict(actualSHA256: String)
  case failed(VaultFailureKind)
}

private struct OpenedVault {
  let session: VaultSession
  let recoveryKey: String
}

private enum VaultBytes {
  static let replaceMethod = "FileManager.replaceItemAt"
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

private func readCapture(for kind: VaultFailureKind) -> ReadCapture {
  switch kind {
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

private func inspectResult(_ kind: VaultFailureKind) -> VaultInspectResult {
  switch kind {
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

private func fileIsMissing(_ error: NSError) -> Bool {
  if error.domain == NSPOSIXErrorDomain, error.code == Int(ENOENT) {
    return true
  }
  let code = CocoaError.Code(rawValue: error.code)
  return code == .fileReadNoSuchFile || code == .fileNoSuchFile
}

func vaultFailureKind(_ error: NSError) -> VaultFailureKind {
  let kind = classifyVaultFailure(error)
  if kind != .cancelled {
    SyntaxLog.failure(SyntaxLog.vault, "Vault file operation", error)
  }
  return kind
}

private func classifyVaultFailure(_ error: NSError) -> VaultFailureKind {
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
