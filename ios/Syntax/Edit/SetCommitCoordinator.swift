import Foundation

private enum MismatchKind {
  case conflict
  case needsReview
}

/// Commits one edit command at a time.
///
/// The command carries the digest captured when the file was read. This type
/// re-reads under file coordination before it writes. A changed revision is not
/// overwritten. Saved is returned only after a later coordinated read matches
/// the candidate digest. The journal is app-local recovery metadata and is
/// removed once that command is resolved.
///
/// Commits each set, then verifies, then confirms. On-device provider cost is
/// measured against that policy rather than silently batching writes.
///
/// `faults` is a test seam. Release builds ignore it, and a nil hook does nothing.
actor SetCommitCoordinator {
  nonisolated let vault: VaultStore
  private let journal: any RecoveryJournalStoring
  private let editor: any WorkoutTextEditing
  private let faults: (any CommitFaultInjecting)?

  init(
    vault: VaultStore,
    journal: any RecoveryJournalStoring,
    editor: any WorkoutTextEditing = SDKWorkoutTextEditor(),
    faults: (any CommitFaultInjecting)? = nil
  ) {
    self.vault = vault
    self.journal = journal
    self.editor = editor
    self.faults = faults
  }

  func readRevision(relativePath: String, root: URL? = nil) async
    -> Result<EditableRevision, EditAcknowledgement>
  {
    guard await vault.recoveryVaultKey() != nil else {
      return .failure(failed(nil, SaveFailureReason.accessLost.message))
    }
    let readResult = await vault.read(relativePath: relativePath, root: root)
    switch readResult {
    case .data(let data, let digest):
      guard let text = String(data: data, encoding: .utf8) else {
        return .failure(failed(nil, SaveFailureReason.unreadable.message))
      }
      let revision = EditableRevision(relativePath: relativePath, text: text, digest: digest)
      return .success(revision)
    case .cancelled, .staleBookmark, .missingFolder, .readOnlyProvider, .timedOut, .failed:
      return .failure(failed(nil, Self.readMessage(readResult)))
    }
  }

  func commit(
    _ command: EditCommand, prepared: (@Sendable (String) async -> Void)? = nil
  ) async throws -> EditAcknowledgement {
    if command.readDigest.isEmpty {
      return failed(command.id, SaveFailureReason.unreadable.message)
    }
    guard let vaultKey = await vault.recoveryVaultKey() else {
      return failed(command.id, SaveFailureReason.accessLost.message)
    }
    let existing: [RecoveryJournalEntry]
    do {
      existing = try journal.entries(vaultKey: vaultKey)
    } catch {
      return failed(command.id, EditCopy.notSaved)
    }
    if let pendingEntry = existing.first(where: { $0.relativePath == command.relativePath }) {
      return pending(pendingEntry.commandID, EditCopy.stillPending)
    }
    let data: Data
    let digest: String
    let readResult = await vault.read(relativePath: command.relativePath)
    switch readResult {
    case .data(let readData, let readDigest):
      data = readData
      digest = readDigest
    case .cancelled, .staleBookmark, .missingFolder, .readOnlyProvider, .timedOut, .failed:
      return failed(command.id, Self.readMessage(readResult))
    }
    if digest != command.readDigest {
      let text = String(data: data, encoding: .utf8) ?? ""
      return refused(
        commandID: command.id,
        relativePath: command.relativePath,
        candidateText: "",
        currentText: text,
        currentDigest: digest,
        kind: .conflict
      )
    }
    guard let markdown = String(data: data, encoding: .utf8) else {
      return failed(command.id, SaveFailureReason.unreadable.message)
    }
    let candidate: String
    do {
      candidate = try editor.candidate(markdown: markdown, mutation: command.mutation)
    } catch {
      SyntaxLog.failure(SyntaxLog.session, "Set edit", error)
      return failed(command.id, Self.editorMessage(error))
    }
    let candidateData = Data(candidate.utf8)
    let entry = RecoveryJournalEntry(
      commandID: command.id,
      relativePath: command.relativePath,
      beforeDigest: command.readDigest,
      afterDigest: FileDigest.sha256(candidateData),
      candidateText: candidate
    )
    if let fault = tripped(.beforeJournalWrite) {
      throw fault
    }
    await prepared?(entry.afterDigest)
    do {
      try journal.write(entry, vaultKey: vaultKey)
    } catch {
      return failed(command.id, EditCopy.notSaved)
    }
    if let fault = tripped(.afterJournalWrite) {
      throw fault
    }
    let result = await vault.commit(
      relativePath: command.relativePath,
      contents: candidateData,
      expectedSHA256: command.readDigest,
      faults: faults
    )
    return try await outcome(
      result,
      entry: entry,
      vaultKey: vaultKey,
      mismatched: .conflict,
      tripConfirm: true
    )
  }

  func commitNew(
    relativePath: String,
    root: URL,
    sourceMarkdown: String,
    mutation: WorkoutCommand,
    commandID: UUID,
    prepared: @Sendable (String) async throws -> Void
  ) async throws -> EditAcknowledgement {
    guard await vault.isOpen(root: root), let vaultKey = await vault.recoveryVaultKey() else {
      return failed(commandID, SaveFailureReason.accessLost.message)
    }
    if let hold = await checkCreatePath(
      relativePath, root: root, commandID: commandID, vaultKey: vaultKey)
    {
      return hold
    }
    let candidate: String
    do {
      candidate = try editor.candidate(markdown: sourceMarkdown, mutation: mutation)
    } catch {
      return failed(commandID, Self.editorMessage(error))
    }
    let candidateData = Data(candidate.utf8)
    let entry = RecoveryJournalEntry(
      commandID: commandID,
      relativePath: relativePath,
      beforeDigest: FileDigest.sha256(Data(sourceMarkdown.utf8)),
      afterDigest: FileDigest.sha256(candidateData),
      candidateText: candidate, createsFile: true, creationRoot: root
    )
    if let fault = tripped(.beforeJournalWrite) { throw fault }
    // The vault and app storage can be on different volumes. Make the first
    // set recoverable before the journal can publish its markdown.
    try await prepared(entry.afterDigest)
    try journal.write(entry, vaultKey: vaultKey)
    if let fault = tripped(.afterJournalWrite) { throw fault }
    let result = await vault.create(
      relativePath: relativePath, contents: candidateData, root: root, faults: faults)
    return try await outcome(
      result, entry: entry, vaultKey: vaultKey, mismatched: .conflict, tripConfirm: true)
  }

  private func checkCreatePath(
    _ path: String, root: URL, commandID: UUID, vaultKey: String
  ) async -> EditAcknowledgement? {
    let existing: [RecoveryJournalEntry]
    do {
      existing = try journal.entries(vaultKey: vaultKey)
    } catch {
      return failed(commandID, EditCopy.notSaved)
    }
    if let pendingEntry = existing.first(where: { $0.relativePath == path }) {
      return pending(pendingEntry.commandID, EditCopy.stillPending)
    }
    let readResult = await vault.read(relativePath: path, root: root)
    switch readResult {
    case .data(let data, let digest):
      return refused(
        commandID: commandID, relativePath: path, candidateText: "",
        currentText: String(data: data, encoding: .utf8) ?? "", currentDigest: digest,
        kind: .conflict)
    case .missingFolder:
      return nil
    case .cancelled, .staleBookmark, .readOnlyProvider, .timedOut, .failed:
      return failed(commandID, Self.readMessage(readResult))
    }
  }

  /// Before digest: retry the recorded candidate once. After digest: confirm
  /// once and do not write. Any other digest: stop for review.
  func recover(commandID: UUID? = nil) async -> EditAcknowledgement {
    guard let vaultKey = await vault.recoveryVaultKey() else {
      return .idle
    }
    let existing: [RecoveryJournalEntry]
    do {
      existing = try journal.entries(vaultKey: vaultKey).filter {
        commandID == nil || $0.commandID == commandID
      }
    } catch {
      return failed(commandID, EditCopy.notSaved)
    }
    if existing.isEmpty {
      return .idle
    }
    var combined: EditAcknowledgement = .idle
    let ordered = existing.sorted { $0.commandID.uuidString < $1.commandID.uuidString }
    for entry in ordered {
      let next = await recoverEntry(entry, vaultKey: vaultKey)
      combined = moreSevere(combined, next)
    }
    return combined
  }

  /// Drops a pending command. This does not write the workout file.
  ///
  /// The entry is marked discarded before deletion. A failed delete stays
  /// failed, and recovery will not apply that candidate.
  func discard(_ acknowledgement: EditAcknowledgement) async -> EditAcknowledgement {
    guard let commandID = acknowledgement.commandID, let vaultKey = await vault.recoveryVaultKey()
    else {
      return .idle
    }
    let existing: [RecoveryJournalEntry]
    do {
      existing = try journal.entries(vaultKey: vaultKey)
    } catch {
      return failed(commandID, EditCopy.notSaved)
    }
    guard var entry = existing.first(where: { $0.commandID == commandID }) else {
      return remove(commandID, vaultKey: vaultKey, resolved: .idle)
    }
    entry.discarded = true
    do {
      try journal.write(entry, vaultKey: vaultKey)
    } catch {
      return failed(commandID, EditCopy.notSaved)
    }
    return remove(commandID, vaultKey: vaultKey, resolved: .idle)
  }

  private func recoverEntry(
    _ entry: RecoveryJournalEntry,
    vaultKey: String
  ) async -> EditAcknowledgement {
    if entry.discarded {
      return remove(entry.commandID, vaultKey: vaultKey, resolved: .idle)
    }
    if entry.createsFile {
      return await recoverCreate(entry, vaultKey: vaultKey)
    }
    let readResult = await vault.read(relativePath: entry.relativePath)
    switch readResult {
    case .data(_, let digest) where digest == entry.afterDigest:
      return await confirmOnce(entry, vaultKey: vaultKey)
    case .data(_, let digest) where digest == entry.beforeDigest:
      let result = await vault.commit(
        relativePath: entry.relativePath,
        contents: Data(entry.candidateText.utf8),
        expectedSHA256: entry.beforeDigest
      )
      do {
        return try await outcome(
          result,
          entry: entry,
          vaultKey: vaultKey,
          mismatched: .needsReview,
          tripConfirm: false
        )
      } catch is CommitFault {
        return pending(entry.commandID, EditCopy.stillPending)
      } catch {
        return failed(entry.commandID, EditCopy.notSaved)
      }
    case .data(let data, let digest):
      let text = String(data: data, encoding: .utf8) ?? ""
      return refused(
        commandID: entry.commandID,
        relativePath: entry.relativePath,
        candidateText: entry.candidateText,
        currentText: text,
        currentDigest: digest,
        kind: .needsReview
      )
    case .cancelled, .staleBookmark, .missingFolder, .readOnlyProvider, .timedOut, .failed:
      return pending(entry.commandID, Self.readPendingMessage(readResult))
    }
  }

  private func recoverCreate(
    _ entry: RecoveryJournalEntry,
    vaultKey: String
  ) async -> EditAcknowledgement {
    if let root = entry.creationRoot, !(await vault.isOpen(root: root)) { return .idle }
    let readResult = await vault.read(relativePath: entry.relativePath, root: entry.creationRoot)
    switch readResult {
    case .data(_, let digest) where digest == entry.afterDigest:
      return await confirmOnce(entry, vaultKey: vaultKey)
    case .data(let data, let digest):
      let text = String(data: data, encoding: .utf8) ?? ""
      return refused(
        commandID: entry.commandID,
        relativePath: entry.relativePath,
        candidateText: entry.candidateText,
        currentText: text,
        currentDigest: digest,
        kind: .needsReview
      )
    case .missingFolder:
      let result = await vault.create(
        relativePath: entry.relativePath,
        contents: Data(entry.candidateText.utf8), root: entry.creationRoot
      )
      do {
        return try await outcome(
          result,
          entry: entry,
          vaultKey: vaultKey,
          mismatched: .needsReview,
          tripConfirm: false
        )
      } catch is CommitFault {
        return pending(entry.commandID, EditCopy.stillPending)
      } catch {
        return failed(entry.commandID, EditCopy.notSaved)
      }
    case .cancelled, .staleBookmark, .readOnlyProvider, .timedOut, .failed:
      return pending(entry.commandID, Self.readPendingMessage(readResult))
    }
  }

  private func confirmOnce(
    _ entry: RecoveryJournalEntry,
    vaultKey: String
  ) async -> EditAcknowledgement {
    switch await vault.read(relativePath: entry.relativePath, root: entry.creationRoot) {
    case .data(_, let digest) where digest == entry.afterDigest:
      return remove(entry.commandID, vaultKey: vaultKey, resolved: saved(entry))
    case .data(let data, let digest):
      let text = String(data: data, encoding: .utf8) ?? ""
      return refused(
        commandID: entry.commandID,
        relativePath: entry.relativePath,
        candidateText: entry.candidateText,
        currentText: text,
        currentDigest: digest,
        kind: .needsReview
      )
    case .cancelled, .staleBookmark, .missingFolder, .readOnlyProvider, .timedOut, .failed:
      return refused(
        commandID: entry.commandID,
        relativePath: entry.relativePath,
        candidateText: entry.candidateText,
        currentText: "",
        currentDigest: "",
        kind: .needsReview
      )
    }
  }

  private func outcome(
    _ result: VaultCommitResult,
    entry: RecoveryJournalEntry,
    vaultKey: String,
    mismatched: MismatchKind,
    tripConfirm: Bool
  ) async throws -> EditAcknowledgement {
    switch result {
    case .confirmed, .unconfirmed, .conflict:
      return try await outcomeFromFile(
        entry,
        vaultKey: vaultKey,
        mismatched: mismatched,
        tripConfirm: tripConfirm
      )
    case .interrupted(let boundary):
      throw CommitFault(boundary: boundary)
    case .readOnlyProvider:
      return failed(entry.commandID, SaveFailureReason.readOnly.message)
    case .cancelled, .timedOut, .staleBookmark, .missingFolder, .failed:
      return pending(entry.commandID, Self.commitPendingMessage(result))
    }
  }

  /// Saved is allowed only when this coordinated read matches the candidate.
  private func outcomeFromFile(
    _ entry: RecoveryJournalEntry,
    vaultKey: String,
    mismatched: MismatchKind,
    tripConfirm: Bool
  ) async throws -> EditAcknowledgement {
    let readResult = await vault.read(relativePath: entry.relativePath, root: entry.creationRoot)
    switch readResult {
    case .data(_, let digest) where digest == entry.afterDigest:
      if tripConfirm, let fault = tripped(.beforeConfirm) {
        throw fault
      }
      return remove(entry.commandID, vaultKey: vaultKey, resolved: saved(entry))
    case .data(_, let digest) where digest == entry.beforeDigest:
      return pending(entry.commandID, EditCopy.stillPending)
    case .data(let data, let digest):
      let text = String(data: data, encoding: .utf8) ?? ""
      return refused(
        commandID: entry.commandID,
        relativePath: entry.relativePath,
        candidateText: entry.candidateText,
        currentText: text,
        currentDigest: digest,
        kind: mismatched
      )
    case .cancelled, .staleBookmark, .missingFolder, .readOnlyProvider, .timedOut, .failed:
      return pending(entry.commandID, Self.readPendingMessage(readResult))
    }
  }

  /// Removes a journal entry. Failure stays failed and does not count as saved.
  private func remove(
    _ commandID: UUID,
    vaultKey: String,
    resolved: EditAcknowledgement
  ) -> EditAcknowledgement {
    do {
      try journal.delete(commandID: commandID, vaultKey: vaultKey)
    } catch {
      return failed(commandID, EditCopy.notSaved)
    }
    return resolved
  }

  private func saved(_ entry: RecoveryJournalEntry) -> EditAcknowledgement {
    .saved(
      EditNotice(commandID: entry.commandID, message: EditCopy.saved, digest: entry.afterDigest)
    )
  }

  private func pending(_ commandID: UUID?, _ message: String) -> EditAcknowledgement {
    .pending(EditNotice(commandID: commandID, message: message, digest: nil))
  }

  private func failed(_ commandID: UUID?, _ message: String) -> EditAcknowledgement {
    SyntaxLog.session.error("Set commit not saved")
    return .failed(EditNotice(commandID: commandID, message: message, digest: nil))
  }

  private func refused(
    commandID: UUID,
    relativePath: String,
    candidateText: String,
    currentText: String,
    currentDigest: String,
    kind: MismatchKind
  ) -> EditAcknowledgement {
    let message = kind == .conflict ? EditCopy.conflict : EditCopy.needsReview
    let hold = EditHold(
      commandID: commandID,
      relativePath: relativePath,
      candidateText: candidateText,
      currentText: currentText,
      currentDigest: currentDigest,
      message: message
    )
    switch kind {
    case .conflict:
      return .conflict(hold)
    case .needsReview:
      return .needsReview(hold)
    }
  }

  private func moreSevere(
    _ current: EditAcknowledgement,
    _ next: EditAcknowledgement
  ) -> EditAcknowledgement {
    rank(next) >= rank(current) ? next : current
  }

  /// Release builds do not consult the hook.
  private func tripped(_ boundary: CommitFaultBoundary) -> CommitFault? {
    #if DEBUG
      return faults?.fault(at: boundary)
    #else
      _ = (faults, boundary)
      return nil
    #endif
  }

  private static func readMessage(_ result: VaultReadResult) -> String {
    SaveFailureReason(result)?.message ?? EditCopy.notSaved
  }

  private static func readPendingMessage(_ result: VaultReadResult) -> String {
    SaveFailureReason(result)?.message ?? EditCopy.stillPending
  }

  private static func commitPendingMessage(_ result: VaultCommitResult) -> String {
    SaveFailureReason(result)?.message ?? EditCopy.stillPending
  }

  private static func editorMessage(_ error: Error) -> String {
    SaveFailureReason(editorError: error)?.message ?? EditCopy.notSaved
  }

  private func rank(_ acknowledgement: EditAcknowledgement) -> Int {
    switch acknowledgement {
    case .needsReview:
      return 5
    case .conflict:
      return 4
    case .pending:
      return 3
    case .failed:
      return 2
    case .saved:
      return 1
    case .idle:
      return 0
    }
  }
}
