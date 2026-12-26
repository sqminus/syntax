import Foundation

extension ActiveWorkoutModel {
  var canEditWorkoutHeader: Bool {
    document != nil && readOnlyReasons == nil && canLogSet
  }

  func updateWorkoutHeader(_ edit: WorkoutHeaderEdit) async -> EditAcknowledgement {
    await queue.turn.acquire()
    let saved = await editPlan(vault: coordinator.vault, edit: edit.candidate)
    if saved { saveSession() }
    let result = acknowledgement
    await queue.turn.release()
    if !saved, result == .idle || result.isSaved { return failed(nil, EditCopy.notSaved) }
    return result
  }

  func renameExercise(_ index: UInt32, to name: String, vault: VaultStore?) async {
    guard let exercise = document?.exercises.first(where: { $0.index == index }),
      exercise.sets.isEmpty
    else { return }
    await replaceExercise(exercise, with: name, vault: vault)
  }

  func replaceExercise(_ exercise: ExerciseRecord, with name: String, vault: VaultStore?) async {
    guard name.caseInsensitiveCompare(exercise.name) != .orderedSame else { return }
    await queue.turn.acquire()
    let index = exercise.index
    if await editPlan(
      vault: vault,
      edit: { source in
        ExerciseHeading.changingLogged(exercise, in: source) {
          ExerciseHeading.renaming(index, to: name, in: $0)
        }
      })
    {
      clearSetEntry(for: index, removing: false)
      session?.setDrafts([:], for: index)
      setDefaults.loggingModes[index] = nil
      setDefaults.distanceUnits[index] = nil
      session?.loggedSets.removeAll { $0.exerciseIndex == index }
      await clearRemovedRest(for: index)
      organization.clearRoundProgress(for: index)
      resetClockIfEmpty()
      selectExercise(index)
    }
    await queue.turn.release()
  }

  func renameWorkout(to title: String) async {
    await queue.turn.acquire()
    await renameWorkoutInTurn(to: title)
    await queue.turn.release()
  }

  @discardableResult
  func renameWorkoutInTurn(to title: String) async -> Bool {
    guard let clean = WorkoutTitleHeading.sanitize(title) else { return false }
    if clean == document?.heading?.title { return true }
    guard
      await editPlan(
        vault: coordinator.vault, edit: { WorkoutTitleHeading.renaming(to: clean, in: $0) }
      )
    else { return false }
    self.title = clean
    saveSession()
    return true
  }

  func removeExercise(_ exercise: ExerciseRecord, vault: VaultStore?) async {
    await queue.turn.acquire()
    let focus = draft.exerciseIndex
    let order = queue.order
    let previous = document?.exercises.map(\.index) ?? []
    if await editPlan(
      vault: vault,
      edit: { source in
        ExerciseHeading.changingLogged(exercise, in: source) {
          ExerciseHeading.removing(exercise.index, from: $0)
        }
      })
    {
      await finishRemoval(of: exercise.index, focus: focus, order: order, previous: previous)
    }
    await queue.turn.release()
  }

  /// Opens the card's set table and adds a row through its focus model.
  func requestAddSet(for index: UInt32) {
    showExercise(index)
    pendingAddSet = index
  }

  private func finishRemoval(
    of index: UInt32, focus: UInt32, order: [UInt32], previous: [UInt32]
  ) async {
    clearSetEntry(for: index, removing: true)
    if !order.isEmpty {
      queue.order = QueueInsert.removing(index, from: order)
    }
    let mapping = Dictionary(
      uniqueKeysWithValues: previous.filter { $0 != index }
        .map { ($0, $0 > index ? $0 - 1 : $0) })
    organization.reconcile(using: mapping)
    await clearRemovedRest(for: index)
    session?.restExerciseIndex = session?.restExerciseIndex.flatMap { mapping[$0] }
    setDefaults.removeExercise(at: index)
    session?.removeExercise(at: index)
    resetClockIfEmpty()
    let count = document?.exercises.count ?? 0
    guard count > 0 else {
      saveSession()
      return
    }
    selectExercise(QueueInsert.focus(afterRemoving: index, focus: focus, count: count))
  }

  private func clearSetEntry(for index: UInt32, removing: Bool) {
    func affected(_ entryIndex: UInt32) -> Bool {
      entryIndex == index || (removing && entryIndex > index)
    }
    if let set = setTimer.timer.set, affected(set.exerciseIndex) { setTimer.cancel() }
    if let editing, affected(editing.exerciseIndex) { cancelEdit() }
  }

  private func clearRemovedRest(for index: UInt32) async {
    guard let session, session.restExerciseIndex == index else { return }
    session.clearRest()
    await liveWorkout.clearRestFeedback()
  }

  private func resetClockIfEmpty() {
    if session != nil, !canFinishWorkout { resetSessionClock() }
  }

  private func editPlan(vault: VaultStore?, edit: (String) -> String?) async -> Bool {
    guard phase != .closing, document != nil, readOnlyReasons == nil, pendingSetLog == nil else {
      return false
    }
    switch acknowledgement {
    case .pending, .conflict, .needsReview: return false
    default: break
    }
    if let staged = stagedWorkout {
      guard updateStagedMarkdown(edit(staged.markdown)) else { return false }
      acknowledgement = .saved(EditNotice(commandID: nil, message: EditCopy.saved, digest: nil))
      return true
    }
    guard let vault, let path = relativePath, let digest = readDigest else {
      acknowledgement = failed(nil, EditCopy.notSaved)
      return false
    }
    let result = await PlanEditActions(vault: vault).write(path: path, digest: digest, edit: edit)
    switch result {
    case .success(let revision):
      guard adoptRevision(revision) else {
        acknowledgement = failed(nil, EditCopy.notSaved)
        return false
      }
      acknowledgement = .saved(
        EditNotice(commandID: nil, message: EditCopy.saved, digest: revision.digest))
      return true
    case .failure(let problem):
      acknowledgement = problem
      return false
    }
  }
}
