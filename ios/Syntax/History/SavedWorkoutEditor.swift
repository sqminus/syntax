import Foundation

/// Owns only the revision and transient card state of a finished file.
@MainActor
final class SavedWorkoutEditor: ExerciseEditing {
  @Published private(set) var document: DocumentView?
  @Published private(set) var acknowledgement: EditAcknowledgement = .idle
  @Published private(set) var draft = SetEntryDraft()
  @Published private(set) var setDefaults = SetDefaults()
  @Published private(set) var organization = WorkoutOrganization()
  @Published var pendingAddSet: UInt32?
  private let coordinator: SetCommitCoordinator
  private let documents: any WorkoutTextEditing
  private let turn = ReorderTurn()
  private var revision: EditableRevision?
  private var pendingNames: [String] = []
  private var overlays: [UInt32: [Int: SetEntryDraft]] = [:]

  init(coordinator: SetCommitCoordinator, documents: any WorkoutTextEditing) {
    self.coordinator = coordinator
    self.documents = documents
  }

  var readDigest: String? { revision?.digest }
  var sessionNote: String? { document?.sessionNote }
  var queuedExercises: [ExerciseRecord] { document?.exercises ?? [] }
  var currentExercise: ExerciseRecord? {
    queuedExercises.first { $0.index == draft.exerciseIndex } ?? queuedExercises.first
  }
  var blocksEntry: Bool {
    switch acknowledgement {
    case .pending, .conflict, .needsReview: true
    case .idle, .saved, .failed: false
    }
  }
  var retainsFocus: Bool { true }
  var canEditWorkoutHeader: Bool { document?.editability == .editable && !blocksEntry }

  func load(relativePath: String) async {
    switch await coordinator.readRevision(relativePath: relativePath) {
    case .success(let file):
      adopt(file)
    case .failure(let problem):
      acknowledgement = problem
    }
  }

  private func adopt(_ file: EditableRevision) {
    do {
      let parsed = try documents.document(markdown: file.text)
      revision = file
      document = parsed
      for exercise in parsed.exercises where !exercise.sets.isEmpty {
        setDefaults.targetSetCounts[exercise.index] = exercise.sets.count
      }
      if let currentExercise { draft.exerciseIndex = currentExercise.index }
    } catch {
      revision = nil
      document = nil
      fail(SaveFailureReason.unreadable.message)
    }
  }

  private func fail(_ message: String, retryable: Bool = false) {
    acknowledgement = .failed(EditNotice(
      commandID: nil, message: message, digest: nil, retryable: retryable))
  }

  func reload() async {
    guard let path = revision?.relativePath else { return }
    await finishReview()
    await load(relativePath: path)
  }

  func finishReview() async {
    pendingNames = []
    acknowledgement = await coordinator.discard(acknowledgement)
  }

  func retry() async {
    if !pendingNames.isEmpty {
      _ = await appendExercises(pendingNames)
      return
    }
    guard let id = acknowledgement.commandID, let path = revision?.relativePath else { return }
    acknowledgement = await coordinator.recover(commandID: id)
    if acknowledgement.isSaved { await load(relativePath: path) }
  }

  func selectExercise(_ index: UInt32) {
    draft = setDefaults.prefilled(draft, for: index, in: queuedExercises)
  }

  func showExercise(_ index: UInt32) {
    organization.collapsed.remove(index)
    selectExercise(index)
  }

  func toggleCollapse(_ index: UInt32) {
    if !organization.collapsed.insert(index).inserted { organization.collapsed.remove(index) }
  }

  func requestAddSet(for index: UInt32) {
    showExercise(index)
    pendingAddSet = index
  }

  func targetSetCount(for exercise: ExerciseRecord) -> Int {
    FocusExerciseKind.targetSetCount(for: exercise, defaults: setDefaults)
  }

  func setLoggingMode(_ mode: ExerciseLoggingMode, for exerciseIndex: UInt32) {
    setDefaults.loggingModes[exerciseIndex] = mode
  }

  func drafts(for index: UInt32) -> [Int: SetEntryDraft] { overlays[index] ?? [:] }

  func bindFocusDrafts(_ focus: ExerciseFocusModel) {
    focus.onChange = { [weak self, weak focus] in
      guard let self, let focus else { return }
      if setDefaults != focus.defaults { setDefaults = focus.defaults }
      overlays[focus.exercise.index] = focus.overlays.filter { $0.key >= focus.exercise.sets.count }
    }
  }

  func applyFocusCommand(_ command: WorkoutCommand) async -> Bool {
    switch command {
    case .addSet, .editSet, .deleteSet: break
    default: return false
    }
    await turn.acquire()
    if canEditWorkoutHeader, let file = revision {
      let edit = EditCommand(
        id: UUID(), relativePath: file.relativePath, readDigest: file.digest, mutation: command)
      acknowledgement = .pending(EditNotice(commandID: edit.id, message: EditCopy.saving, digest: nil))
      do {
        acknowledgement = try await coordinator.commit(edit)
        if acknowledgement.isSaved {
          await load(relativePath: file.relativePath)
          if let currentExercise {
            overlays[currentExercise.index] = overlays[currentExercise.index]?.filter {
              $0.key >= currentExercise.sets.count
            }
          }
        }
      } catch {
        fail(EditCopy.notSaved)
      }
    } else {
      await turn.release()
      return false
    }
    let saved = acknowledgement.isSaved
    await turn.release()
    return saved
  }

  func updateWorkoutHeader(_ edit: WorkoutHeaderEdit) async -> EditAcknowledgement {
    await change(edit.candidate)
    return acknowledgement
  }

  func renameWorkout(to title: String) async {
    guard let clean = WorkoutTitleHeading.sanitize(title) else { return }
    await change { WorkoutTitleHeading.renaming(to: clean, in: $0) }
  }

  func replaceExercise(_ exercise: ExerciseRecord, with name: String, vault: VaultStore?) async {
    guard name.caseInsensitiveCompare(exercise.name) != .orderedSame else { return }
    await change { source in
      ExerciseHeading.changingLogged(exercise, in: source) {
        ExerciseHeading.renaming(exercise.index, to: name, in: $0)
      }
    }
    if acknowledgement.isSaved {
      overlays[exercise.index] = nil
      setDefaults.loggingModes[exercise.index] = nil
      setDefaults.distanceUnits[exercise.index] = nil
      selectExercise(exercise.index)
    }
  }

  func removeExercise(_ exercise: ExerciseRecord, vault: VaultStore?) async {
    let index = exercise.index
    let previous = queuedExercises.map(\.index)
    await change { source in
      ExerciseHeading.changingLogged(exercise, in: source) { ExerciseHeading.removing(index, from: $0) }
    }
    guard acknowledgement.isSaved else { return }
    let mapping = Dictionary(uniqueKeysWithValues: previous.filter { $0 != index }
      .map { ($0, $0 > index ? $0 - 1 : $0) })
    organization.reconcile(using: mapping)
    overlays = Dictionary(uniqueKeysWithValues: overlays.compactMap { key, value in
      mapping[key].map { ($0, value) }
    })
    setDefaults.removeExercise(at: index)
    if !queuedExercises.isEmpty {
      selectExercise(QueueInsert.focus(
        afterRemoving: index, focus: draft.exerciseIndex, count: queuedExercises.count))
    }
  }

  private func change(_ edit: (String) -> String?) async {
    await turn.acquire()
    if canEditWorkoutHeader, let file = revision {
      acknowledgement = .pending(EditNotice(commandID: nil, message: EditCopy.saving, digest: nil))
      switch await PlanEditActions(vault: coordinator.vault).write(
        path: file.relativePath, digest: file.digest, edit: edit)
      {
      case .success(let updated):
        acknowledgement = .saved(EditNotice(commandID: nil, message: EditCopy.saved, digest: updated.digest))
        adopt(updated)
      case .failure(let problem): acknowledgement = problem
      }
    }
    await turn.release()
  }

  func appendExercises(_ names: [String]) async -> UInt32? {
    guard canEditWorkoutHeader, let path = revision?.relativePath else { return nil }
    await turn.acquire()
    let outcome = await ExerciseAppender(vault: coordinator.vault).append(names: names, path: path)
    await load(relativePath: path)
    await turn.release()
    switch outcome {
    case .appended(let index, let skipped):
      pendingNames = []
      acknowledgement = .idle
      if !skipped.isEmpty { fail(ExerciseAppender.skippedMessage(skipped)) }
      return index
    case .failed(let reason):
      pendingNames = names
      fail(reason.message, retryable: true)
      return nil
    }
  }
}
