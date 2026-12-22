import Foundation

enum ActiveCopy {
  static let screenTitle = String(localized: "Active workout")
  static let start = String(localized: "Start")
  static let logSet = String(localized: "Log set")
  static let addSet = String(localized: "Add set")
  static let saveSet = String(localized: "Save set")
  static let edit = String(localized: "Edit")
  static let delete = String(localized: "Delete")
  static let cancelEdit = String(localized: "Cancel")
  static let finish = String(localized: "Finish workout")
  static let readOnly =
    String(localized: "Syntax cannot edit some lines in this file, so it is read-only. Nothing was changed.")
  static let distance = String(localized: "Distance")
  static let time = String(localized: "Time")
  static let load = String(localized: "Load")
  static let weight = String(localized: "Weight")
  static let reps = String(localized: "Reps")
  static let note = String(localized: "Note")
  static let rpe = "RPE"
  static let warmup = String(localized: "Warm-up")
  static let kilograms = "kg"
  static let pounds = "lbs"
  static let bodyweight = String(localized: "Bodyweight")
  static let title = String(localized: "Title")
  static let weightAndReps = String(localized: "Weight and reps")
  static let savingWorkout = String(localized: "Saving this workout.")
  static let exercise = String(localized: "Exercise")
}

enum ActiveWorkoutFiles {
  static func isoDate(_ date: Date = Date(), calendar: Calendar = HistoryStatsDates.calendar)
    -> String
  {
    VaultDayKey.format(
      date, calendar: calendar, missingYear: 1970, missingMonth: 1, missingDay: 1)
  }

  static func relativePath(on date: Date = Date(), calendar: Calendar = HistoryStatsDates.calendar)
    -> String
  {
    let day = isoDate(date, calendar: calendar)
    let clock = calendar.dateComponents([.hour, .minute, .second], from: date)
    let stamp = String(
      format: "%02d%02d%02d",
      clock.hour ?? 0,
      clock.minute ?? 0,
      clock.second ?? 0
    )
    return "workouts/\(day)_\(stamp).workout.md"
  }
}

/// `savedWorkout` edits a finished file from History; it never owns the live session.
enum ActiveWorkoutMode: Equatable {
  case live
  case savedWorkout
}

struct SetAddress: Equatable {
  var exerciseIndex: UInt32
  var setIndex: UInt32
}

/// Active workout edits. Markdown bytes come only from the SDK candidate.
@MainActor
final class ActiveWorkoutModel: ObservableObject {
  @Published private(set) var document: DocumentView?
  @Published internal(set) var acknowledgement: EditAcknowledgement = .idle
  @Published private(set) var relativePath: String?
  @Published private(set) var readDigest: String?
  @Published var draft = SetEntryDraft()
  @Published var title = "Workout"
  var setDefaults = SetDefaults()
  @Published private(set) var editing: SetAddress?
  @Published internal(set) var session: WorkoutSession?
  @Published internal(set) var computedDuration = ""
  /// Names whose headings did not land; Try Again writes them.
  @Published var pendingHeadings: [NextWorkoutExercise] = []
  /// A card menu asked for one more set row on this exercise.
  @Published var pendingAddSet: UInt32?
  let queue = ExerciseQueueState()
  @Published var organization = WorkoutOrganization()
  var nextSupersetExercise: UInt32? {
    get { organization.nextRoundExercise }
    set { organization.nextRoundExercise = newValue }
  }
  var pendingSetLog: PendingSetLog?
  lazy var setTimer = SessionSetTimer()
  lazy var liveWorkout = LiveWorkoutSession(workout: self)
  var healthWriter = HealthKitWorkoutWriter.shared
  var restActivity: any RestLiveActivityControlling = RestLiveActivityManager.shared
  var restNotifications: any RestNotificationScheduling = SystemRestNotificationScheduler()
  let coordinator: SetCommitCoordinator
  let documents: any WorkoutTextEditing
  let restore: SessionRestore
  let mode: ActiveWorkoutMode
  var stagedWorkout: StagedWorkout?
  var isStaged: Bool { stagedWorkout != nil }
  @Published var isSavingFirstSet = false
  var isClosing = false
  @Published var isFinishing = false
  var hasWorkout: Bool { relativePath != nil || isStaged }
  init(
    coordinator: SetCommitCoordinator, documents: any WorkoutTextEditing,
    sessionRoot: URL? = nil, mode: ActiveWorkoutMode = .live
  ) {
    self.coordinator = coordinator
    self.documents = documents
    self.restore = SessionRestore(root: Self.resolveSessionRoot(sessionRoot))
    self.mode = mode
  }
  var isEditingSavedWorkout: Bool { mode == .savedWorkout }
  func load(relativePath: String) async {
    self.relativePath = relativePath
    await refreshDocument()
    // A saved file has no session, so nothing below can touch a minimized live workout.
    guard !isEditingSavedWorkout else {
      matchTargetsToLoggedSets()
      return
    }
    if let snapshot = try? restore.load(), snapshot.stage == nil, snapshot.workoutPath == relativePath {
      installSession(from: snapshot)
    } else if document != nil {
      resetOrganization()
      session = WorkoutSession(workoutPath: relativePath)
      saveSession()
    }
  }
  func resetOrganization() {
    queue.order = []
    organization = WorkoutOrganization()
    pendingSetLog = nil
  }

  func addSetSlot() {
    if let exercise = document?.exercises.first(where: { $0.index == draft.exerciseIndex }) {
      setDefaults.targetSetCounts[exercise.index] = targetSetCount(for: exercise) + 1
    } else {
      setDefaults.addTargetSet(for: draft.exerciseIndex)
    }
    saveSession()
    objectWillChange.send()
  }
  func targetSetCount(for exercise: ExerciseRecord) -> Int {
    FocusExerciseKind.targetSetCount(for: exercise, defaults: setDefaults)
  }
  func logSet() async {
    guard canLogSet else { return }
    guard let spec = draft.spec() else {
      acknowledgement = failed(nil, SaveFailureReason.invalidInput().message)
      return
    }
    if isStaged {
      await logFirstSet(exerciseIndex: draft.exerciseIndex, spec: spec)
      return
    }
    guard let path = relativePath, let digest = readDigest else {
      acknowledgement = failed(nil, SaveFailureReason.unreadable.message)
      return
    }
    let mutation: WorkoutCommand
    if let editing {
      mutation = .editSet(
        exerciseIndex: editing.exerciseIndex,
        setIndex: editing.setIndex,
        draft: spec
      )
    } else {
      mutation = .addSet(exerciseIndex: draft.exerciseIndex, draft: spec)
    }
    await commit(path: path, digest: digest, mutation: mutation, saving: EditCopy.saving)
  }
  func beginEdit(exercise: ExerciseRecord, set: SetRecord) {
    editing = SetAddress(exerciseIndex: exercise.index, setIndex: set.index)
    draft = SetEntryDraft.from(set: set, exerciseIndex: exercise.index)
  }
  func cancelEdit() {
    editing = nil
    let exerciseIndex = draft.exerciseIndex
    draft = SetEntryDraft()
    draft.exerciseIndex = exerciseIndex
  }
  func deleteSet(exerciseIndex: UInt32, setIndex: UInt32) async {
    guard !isFinishing else { return }
    guard let path = relativePath, let digest = readDigest else {
      acknowledgement = failed(nil, EditCopy.notSaved)
      return
    }
    await commit(
      path: path,
      digest: digest,
      mutation: .deleteSet(exerciseIndex: exerciseIndex, setIndex: setIndex),
      saving: EditCopy.saving
    )
  }
  func reload() async {
    await queue.turn.acquire()
    await reconcileReload()
    await queue.turn.release()
  }

  private func reconcileReload() async {
    if isStaged {
      await discardPreparedFirstSet()
      return
    }
    let path = acknowledgement.relativePath ?? relativePath
    let previousExercises = document?.exercises
    let previousDigest = readDigest
    let snapshot = path == relativePath ? sessionSnapshot() : nil
    await discardPendingEdit()
    guard let path else { return }
    relativePath = path
    await refreshDocument()
    if readDigest != previousDigest, let snapshotDocument = document,
      let previousExercises, snapshotDocument.exercises != previousExercises,
      var restored = snapshot
    {
      // An external change can make identical headings impossible to distinguish.
      let wasPreparedSet = restored.pendingSetLog?.candidateDigest == readDigest
      if !wasPreparedSet { restored.pendingSetLog = nil }
      cancelEdit()
      installSession(from: restored, trustDuplicatePositions: wasPreparedSet)
    } else if readDigest != previousDigest, snapshot?.pendingSetLog?.candidateDigest != readDigest {
      pendingSetLog = nil
      saveSession()
    }
  }
  func retry() async {
    if isStaged, pendingSetLog != nil {
      await queue.turn.acquire()
      if !isClosing { await recoverFirstSet() }
      await queue.turn.release()
      return
    }
    if !pendingHeadings.isEmpty {
      if let index = await appendExercises(planned: pendingHeadings), index == draft.exerciseIndex {
        selectExercise(index)
      }
      return
    }
    await queue.turn.acquire()
    let prior = pendingSetLog
    let previous = prior == nil ? nil : await currentRevision()
    let result = await coordinator.recover()
    if prior != nil || result.isSaved, let current = await currentRevision() {
      if let prior, current.digest == prior.candidateDigest {
        adoptRevision(current)
        observeRecoveredSetLog(alreadyOnDisk: previous?.digest == prior.candidateDigest)
      } else if case .saved(let notice) = result, current.digest == notice.digest {
        adoptRevision(current)
      }
    }
    acknowledgement = result
    await queue.turn.release()
  }
  func finishReview() async {
    pendingHeadings = []
    if isStaged {
      await queue.turn.acquire()
      await discardPreparedFirstSet()
      await queue.turn.release()
    } else {
      await discardPendingEdit()
    }
  }
  func discardPendingEdit() async {
    let discarded = acknowledgement.commandID
    acknowledgement = await coordinator.discard(acknowledgement)
    if acknowledgement == .idle, pendingSetLog?.commandID == discarded {
      pendingSetLog = nil
      saveSession()
    }
  }
  func selectExercise(_ index: UInt32) {
    draft = setDefaults.prefilled(draft, for: index, in: document?.exercises ?? [])
    session?.currentExerciseIndex = index
    saveSession()
  }
  func commitInTurn(
    path: String, digest: String, mutation: WorkoutCommand, saving: String
  ) async {
    guard !isClosing else { return }
    guard readOnlyReasons == nil else {
      acknowledgement = failed(nil, ActiveCopy.readOnly)
      return
    }
    let commandID = UUID()
    acknowledgement = .pending(EditNotice(commandID: nil, message: saving, digest: nil))
    let command = EditCommand(
      id: commandID, relativePath: path, readDigest: digest, mutation: mutation)
    let result: EditAcknowledgement
    do {
      result = try await coordinator.commit(command, prepared: prepareSetLog(command))
    } catch {
      acknowledgement = failed(commandID, EditCopy.notSaved)
      return
    }
    if case .saved(let notice) = result {
      await applySavedMutation(mutation, digest: notice.digest)
    }
    acknowledgement = result
  }

  private func applySavedMutation(_ mutation: WorkoutCommand, digest: String?) async {
    setDefaults.record(mutation, in: document?.exercises ?? [])
    switch mutation {
    case .addSet(let index, let spec) where !isEditingSavedWorkout:
      let slot = document?.exercises.first { $0.index == index }?.sets.count ?? 0
      let now = Date()
      session?.didLogCurrentSet(
        SessionLoggedSet(exerciseIndex: index, text: ""), at: slot, date: now)
      pendingSetLog = nil
      registerRest(after: index, warmup: spec.warmup, at: now)
      saveSession(changedSetCount: (index, 1), documentDigest: digest)
    case .deleteSet(let exerciseIndex, let index) where !isEditingSavedWorkout:
      let startedAt = session?.startedAt
      session?.didDeleteSet(exerciseIndex: exerciseIndex, at: Int(index))
      if document?.exercises.reduce(0, { $0 + $1.sets.count }) == 1 {
        resetSessionClock()
      } else {
        session?.startedAt = startedAt
      }
      saveSession(changedSetCount: (exerciseIndex, -1), documentDigest: digest)
    case .finishWorkout where !isEditingSavedWorkout:
      await endLiveWorkoutAndClearRestore()?.value
      session = nil
    default:
      break
    }
    editing = nil
    let exerciseIndex = draft.exerciseIndex
    draft = SetEntryDraft()
    draft.exerciseIndex = exerciseIndex
    if await refreshDocument() {
      selectExercise(exerciseIndex)
    }
  }

  private func currentRevision() async -> EditableRevision? {
    guard let path = relativePath,
      case .success(let revision) = await coordinator.readRevision(relativePath: path),
      path == relativePath
    else { return nil }
    return revision
  }

  @discardableResult
  func refreshDocument() async -> Bool {
    guard let revision = await currentRevision() else { return false }
    return adoptRevision(revision)
  }

  @discardableResult
  func adoptRevision(_ revision: EditableRevision) -> Bool {
    guard let view = try? documents.document(markdown: revision.text) else { return false }
    readDigest = revision.digest
    document = view
    if editing == nil {
      let known = view.exercises.contains { $0.index == draft.exerciseIndex }
      if !known, let first = view.exercises.first {
        draft.exerciseIndex = first.index
      }
    }
    return true
  }

  func adoptStagedDocument(_ view: DocumentView, staged: StagedWorkout) {
    stagedWorkout = staged
    document = view
  }

  func adoptFirstSet(_ revision: EditableRevision) -> Bool {
    guard adoptRevision(revision) else { return false }
    relativePath = revision.relativePath
    stagedWorkout = nil
    return true
  }

  func failed(_ commandID: UUID?, _ message: String) -> EditAcknowledgement {
    .failed(EditNotice(commandID: commandID, message: message, digest: nil))
  }

  /// A finished file has no planned rows; the global target would add empty ones.
  private func matchTargetsToLoggedSets() {
    for exercise in document?.exercises ?? [] where !exercise.sets.isEmpty {
      setDefaults.targetSetCounts[exercise.index] = exercise.sets.count
    }
  }
}
