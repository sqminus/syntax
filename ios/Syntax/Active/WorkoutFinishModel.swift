import Foundation

@MainActor @Observable final class WorkoutFinishModel {
  private(set) var summary: [ExerciseRecord]?
  private(set) var priorBests: [String: ExerciseBests]?
  private(set) var duration = ""
  private(set) var title = ""
  private(set) var repeatPlan: RepeatLastPlan?
  private(set) var savedWorkout: HistoryWorkout?
  private var savedDigest: String?
  private var savedIndexSession: Int?
  private var savedRoot: URL?
  private(set) var status: EditAcknowledgement = .idle
  private let vault: VaultStore
  private let workoutIndex: VaultWorkoutIndex?

  // The summary view receives the saved exercises and the clock string. The
  // heading is known only while that file is read, so the view asks the model
  // that performed the save.
  static weak var current: WorkoutFinishModel?

  init(vault: VaultStore, workoutIndex: VaultWorkoutIndex? = nil) {
    self.workoutIndex = workoutIndex
    self.vault = vault
    Self.current = self
  }

  func reset() {
    summary = nil
    priorBests = nil
    duration = ""
    title = ""
    repeatPlan = nil
    savedWorkout = nil
    savedDigest = nil
    savedIndexSession = nil
    savedRoot = nil
    status = .idle
  }

  func finish(
    path: String?, expectedDigest: String?, exercises: [ExerciseRecord], elapsedSeconds: UInt32?
  ) async {
    Self.current = self
    guard let path, let expectedDigest, FinishCleanup.canFinish(exercises) else { return }
    guard let root = await vault.openRoot() else {
      fail()
      return
    }
    let session = workoutIndex?.sessionID
    priorBests = workoutIndex?.exercises.bestsByName
    status = .pending(EditNotice(commandID: nil, message: "Saving", digest: nil))
    guard case .data(let data, let digest) = await vault.read(relativePath: path, root: root),
      let source = String(data: data, encoding: .utf8)
    else {
      fail()
      return
    }
    // A file that changed may no longer be workout markdown, so the digest is
    // compared before that text is parsed.
    guard digest == expectedDigest else {
      status = conflict(path: path, candidate: "", current: source, digest: digest)
      return
    }
    guard let document = try? parseDocument(markdown: source) else {
      fail()
      return
    }
    guard document.editability == .editable else {
      status = .failed(EditNotice(commandID: nil, message: ActiveCopy.readOnly, digest: nil))
      return
    }
    // Older headingless logs can still finish, but have no metadata insertion point.
    let secondsToSave = document.heading == nil ? nil : elapsedSeconds
    guard
      let candidate = try? FinishCleanup.finishedMarkdown(
        source, exercises: exercises, elapsedSeconds: secondsToSave)
    else {
      fail()
      return
    }
    let result = await vault.commit(
      relativePath: path, contents: Data(candidate.utf8), expectedSHA256: digest, root: root
    )
    await complete(
      result, path: path, document: document, source: source, candidate: candidate,
      digest: digest, exercises: exercises, elapsedSeconds: elapsedSeconds, indexSession: session,
      root: root)
  }

  private func complete(
    _ result: VaultCommitResult, path: String, document: DocumentView, source: String,
    candidate: String, digest: String, exercises: [ExerciseRecord], elapsedSeconds: UInt32?,
    indexSession: Int?, root: URL
  ) async {
    switch result {
    case .confirmed(let confirmation):
      let name = (path as NSString).lastPathComponent
      let workout = VaultHistoryReader.workout(named: name, data: Data(candidate.utf8))
      if let indexSession {
        await workoutIndex?.publishFinished(workout, session: indexSession)
      }
      savedWorkout = workout
      savedDigest = confirmation.sha256
      savedIndexSession = indexSession
      savedRoot = root
      repeatPlan = workout.repeatPlan
      title = document.heading?.title.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
      duration = savedDuration(in: document, elapsedSeconds: elapsedSeconds)
      summary = FinishCleanup.remaining(exercises)
      status = .saved(EditNotice(commandID: nil, message: "Saved", digest: nil))
    case .conflict:
      status = conflict(path: path, candidate: candidate, current: source, digest: digest)
    default:
      fail()
    }
  }

  func updateSavedNote(_ note: String) async -> EditAcknowledgement {
    guard let workout = savedWorkout, let digest = savedDigest, let root = savedRoot,
      savedIndexSession == workoutIndex?.sessionID
    else { return unsavedNote() }
    let path = "workouts/\(workout.fileName)"
    let edit = WorkoutHeaderEdit.note(note)
    switch await PlanEditActions(vault: vault).write(
      path: path, digest: digest, root: root, edit: edit.candidate)
    {
    case .success(let revision):
      guard savedDigest == digest, savedIndexSession == workoutIndex?.sessionID else {
        return unsavedNote()
      }
      savedDigest = revision.digest
      savedWorkout = VaultHistoryReader.workout(
        named: workout.fileName, data: Data(revision.text.utf8))
      if let savedIndexSession {
        await workoutIndex?.changed(workout.fileName, session: savedIndexSession)
      }
      return .saved(EditNotice(commandID: nil, message: EditCopy.saved, digest: revision.digest))
    case .failure(let problem):
      return problem
    }
  }

  func reloadSavedNote() async -> String? {
    guard let workout = savedWorkout, let root = savedRoot,
      savedIndexSession == workoutIndex?.sessionID,
      case .data(let data, let digest) = await vault.read(
        relativePath: "workouts/\(workout.fileName)", root: root),
      savedWorkout?.fileName == workout.fileName, savedIndexSession == workoutIndex?.sessionID
    else { return nil }
    let latest = VaultHistoryReader.workout(named: workout.fileName, data: data)
    guard latest.isEditable else { return nil }
    savedDigest = digest
    savedWorkout = latest
    return latest.parsed?.sessionNote ?? ""
  }

  private func unsavedNote() -> EditAcknowledgement {
    .failed(EditNotice(commandID: nil, message: EditCopy.notSaved, digest: nil))
  }

  private func savedDuration(in document: DocumentView, elapsedSeconds: UInt32?) -> String {
    let existing = document.metadata.first {
      $0.key.caseInsensitiveCompare("duration") == .orderedSame
    }?.value
    return WorkoutClock.duration(existing: existing, elapsedSeconds: elapsedSeconds)
  }

  private func conflict(
    path: String, candidate: String, current: String, digest: String
  ) -> EditAcknowledgement {
    .conflict(
      EditHold(
        commandID: UUID(), relativePath: path, candidateText: candidate, currentText: current,
        currentDigest: digest, message: "This file changed elsewhere."
      ))
  }

  private func fail() {
    status = .failed(
      EditNotice(
        commandID: nil, message: "Could not save. Your numbers are still here.", digest: nil
      ))
  }
}
