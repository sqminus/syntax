import Foundation

struct StagedWorkout {
  var markdown: String
  let root: URL
  var upNext: (link: UpNextLink, digest: String)?
  var scheduled: (link: ScheduleLink, date: String, revision: String?)?
}

extension DocumentView {
  /// The default heading alone is just the empty training screen.
  var hasStagedContent: Bool {
    if !exercises.isEmpty || sessionNote != nil { return true }
    let title = heading?.title.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    return !title.isEmpty && title != RoutineGenerator.freestyleTitle
  }
}

extension ActiveWorkoutModel {
  var hasResumableWorkout: Bool {
    relativePath != nil
      || (stagedWorkout != nil && (document?.hasStagedContent == true || pendingSetLog != nil))
  }

  /// A staged session belongs to exactly one writable vault. A temporary loss of
  /// access must not turn it into a missing workout or drop the local draft.
  func resumeStage(_ snapshot: SessionSnapshot, root: URL) -> Bool {
    guard phase == .idle,
      let stage = snapshot.stage,
      stage.root.standardizedFileURL.path == root.standardizedFileURL.path,
      snapshot.creationRoot == nil, snapshot.pendingSetLog == nil, snapshot.loggedSets.isEmpty,
      let view = try? documents.document(markdown: stage.markdown), view.editability == .editable,
      view.hasStagedContent,
      view.exercises.allSatisfy({ $0.sets.isEmpty }),
      view.exercises.map(\.rawHeading) == snapshot.exerciseHeadings,
      !view.metadata.contains(where: {
        $0.key.lowercased() == "status" && $0.value.lowercased() == "finished"
      })
    else { return false }
    var staged = StagedWorkout(markdown: stage.markdown, root: root)
    if let digest = stage.upNextDigest { staged.upNext = (UpNextLink(), digest) }
    if let date = stage.scheduledDate {
      staged.scheduled = (ScheduleLink(), date, stage.scheduledRevision)
    }
    adoptStagedDocument(view, staged: staged)
    if let heading = view.heading?.title { title = heading }
    installSession(from: snapshot, trustDuplicatePositions: true)
    return true
  }

  func stage(title: String, date: Date = .now, note: String? = nil, root: URL) {
    guard phase == .idle else { return }
    let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
    let command = WorkoutCommand.startWorkout(
      title: title.isEmpty ? nil : title, date: ActiveWorkoutFiles.isoDate(date))
    let source = "status: in-progress\n" + WorkoutNote.markdown(note)
    guard let markdown = try? documents.candidate(markdown: source, mutation: command),
      let view = try? documents.document(markdown: markdown)
    else {
      acknowledgement = failed(nil, EditCopy.notSaved)
      return
    }
    adoptStagedDocument(view, staged: StagedWorkout(markdown: markdown, root: root))
    resetOrganization()
    session = WorkoutSession(workoutPath: ActiveWorkoutFiles.relativePath(on: date))
    saveSession()
    acknowledgement = .idle
  }

  @discardableResult
  func updateStagedMarkdown(_ markdown: String?) -> Bool {
    guard var staged = stagedWorkout, let markdown,
      let view = try? documents.document(markdown: markdown)
    else {
      acknowledgement = failed(nil, EditCopy.notSaved)
      return false
    }
    staged.markdown = markdown
    adoptStagedDocument(view, staged: staged)
    return true
  }

  func logFirstSet(exerciseIndex: UInt32, spec: SetSpec) async {
    guard phase == .staged else { return }
    phase = .savingFirstSet
    defer { if phase == .savingFirstSet { phase = .staged } }
    await queue.turn.acquire()
    if phase != .closing, let staged = stagedWorkout, let session, pendingSetLog == nil {
      let mutation = WorkoutCommand.addSet(exerciseIndex: exerciseIndex, draft: spec)
      let timestamp = Date()
      for offset in 0..<30 {
        let path = ActiveWorkoutFiles.relativePath(on: timestamp.addingTimeInterval(Double(offset)))
        session.workoutPath = path
        await writeFirstSet(path: path, staged: staged, mutation: mutation)
        guard case .conflict = acknowledgement, pendingSetLog == nil else { break }
      }
    }
    await queue.turn.release()
  }

  private func writeFirstSet(path: String, staged: StagedWorkout, mutation: WorkoutCommand) async {
    let id = UUID()
    acknowledgement = .pending(EditNotice(commandID: id, message: EditCopy.saving, digest: nil))
    let result: EditAcknowledgement
    do {
      result = try await coordinator.commitNew(
        relativePath: path, root: staged.root, sourceMarkdown: staged.markdown,
        mutation: mutation, commandID: id
      ) { [weak self] digest in
        guard let self else { throw CocoaError(.fileWriteUnknown) }
        try await self.prepareFirstSet(
          id: id, mutation: mutation, digest: digest, root: staged.root)
      }
    } catch {
      result =
        pendingSetLog == nil
        ? failed(id, EditCopy.notSaved)
        : .pending(EditNotice(commandID: id, message: EditCopy.stillPending, digest: nil))
    }
    if result.isSaved, let path = session?.workoutPath {
      let read = await coordinator.vault.read(relativePath: path, root: staged.root)
      if !adoptWrittenFirstSet(path: path, read: read, alreadyOnDisk: false) {
        acknowledgement = retryFirstSet(id: id, read: read)
        return
      }
    }
    acknowledgement = retryableFirstSetOutcome(result)
  }

  private func prepareFirstSet(id: UUID, mutation: WorkoutCommand, digest: String, root: URL)
    async throws
  {
    guard await coordinator.vault.isOpen(root: root), stagedWorkout?.root == root, phase != .closing,
      case .addSet(let index, let spec) = mutation, let session,
      var snapshot = sessionSnapshot()
    else { throw CocoaError(.fileWriteUnknown) }
    let attempt = PendingSetLog(
      commandID: id, exercise: index, warmup: spec.warmup, recordedAt: .now, candidateDigest: digest
    )
    snapshot.pendingSetLog = attempt
    snapshot.creationRoot = root
    try saveSnapshotImmediate(snapshot)
    pendingSetLog = attempt
    if let upNext = stagedWorkout?.upNext {
      upNext.link.record(path: session.workoutPath, sha256: upNext.digest)
    }
    if let scheduled = stagedWorkout?.scheduled {
      scheduled.link.record(
        path: session.workoutPath, date: scheduled.date, revision: scheduled.revision,
        vaultKey: await coordinator.vault.calendarVaultKey())
    }
  }

  func recoverFirstSet() async {
    guard let path = session?.workoutPath, let attempt = pendingSetLog,
      let root = stagedWorkout?.root
    else { return }
    guard phase == .staged else { return }
    phase = .savingFirstSet
    defer { if phase == .savingFirstSet { phase = .staged } }
    let before = await coordinator.vault.read(relativePath: path, root: root)
    let result = await coordinator.recover(commandID: attempt.commandID)
    guard result.isSaved || result == .idle else {
      acknowledgement = retryableFirstSetOutcome(result)
      return
    }
    let read = await coordinator.vault.read(relativePath: path, root: root)
    if adoptWrittenFirstSet(path: path, read: read, alreadyOnDisk: matchesFirstSet(before)) {
      acknowledgement = .saved(
        EditNotice(commandID: attempt.commandID, message: EditCopy.saved, digest: readDigest))
    } else if result == .idle, await firstSetIsAbsent(read, root: root) {
      clearFirstSetAttempt()
      acknowledgement = failed(nil, EditCopy.notSaved)
    } else {
      acknowledgement = retryFirstSet(id: attempt.commandID, read: read)
    }
  }

  func discardPreparedFirstSet() async {
    guard let path = session?.workoutPath, let attempt = pendingSetLog,
      let root = stagedWorkout?.root
    else {
      acknowledgement = .idle
      return
    }
    let notice = EditNotice(
      commandID: attempt.commandID, message: EditCopy.stillPending, digest: nil)
    acknowledgement = await coordinator.discard(.pending(notice))
    guard acknowledgement == .idle else { return }
    let read = await coordinator.vault.read(relativePath: path, root: root)
    if await firstSetIsAbsent(read, root: root) {
      clearFirstSetAttempt()
    } else if !adoptWrittenFirstSet(path: path, read: read, alreadyOnDisk: true) {
      acknowledgement = retryFirstSet(id: attempt.commandID, read: read)
    }
  }

  private func retryableFirstSetOutcome(_ outcome: EditAcknowledgement) -> EditAcknowledgement {
    guard pendingSetLog != nil, case .failed(var notice) = outcome else { return outcome }
    notice.retryable = true
    return .failed(notice)
  }

  private func retryFirstSet(id: UUID, read: VaultReadResult) -> EditAcknowledgement {
    let message = SaveFailureReason(read)?.message ?? EditCopy.stillPending
    return .pending(EditNotice(commandID: id, message: message, digest: nil))
  }

  private func firstSetIsAbsent(_ read: VaultReadResult, root: URL) async -> Bool {
    switch read {
    case .success: !matchesFirstSet(read)
    case .failure(.missingFolder): await coordinator.vault.isOpen(root: root)
    default: false
    }
  }

  private func matchesFirstSet(_ read: VaultReadResult) -> Bool {
    guard case .success((_, let digest)) = read else { return false }
    return digest == pendingSetLog?.candidateDigest
  }

  private func clearFirstSetAttempt() {
    if let attempt = pendingSetLog, (try? restore.load())?.pendingSetLog == attempt {
      clearRestoreImmediate()
    }
    pendingSetLog = nil
    stagedWorkout?.upNext?.link.clear()
    stagedWorkout?.scheduled?.link.clear()
    if phase != .closing { saveSession() }
  }

  private func adoptWrittenFirstSet(path: String, read: VaultReadResult, alreadyOnDisk: Bool)
    -> Bool
  {
    guard stagedWorkout != nil, let attempt = pendingSetLog,
      case .success((let data, let digest)) = read,
      digest == attempt.candidateDigest, let text = String(data: data, encoding: .utf8),
      adoptFirstSet(EditableRevision(relativePath: path, text: text, digest: digest))
    else { return false }
    cancelEdit()
    observeRecoveredSetLog(alreadyOnDisk: alreadyOnDisk)
    selectExercise(attempt.exercise)
    return true
  }
}
