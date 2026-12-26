import Foundation

extension ActiveWorkoutModel {
  /// Returns the first new heading's index, or nil with a retryable notice.
  ///
  /// The document is re-read on every outcome, so one failed add never leaves
  /// a stale digest behind that would refuse every later add and set.
  @discardableResult
  func appendExercises(_ names: [String]) async -> UInt32? {
    await appendExercises(planned: names.map { NextWorkoutExercise(name: $0) })
  }

  @discardableResult
  func appendExercises(planned exercises: [NextWorkoutExercise]) async -> UInt32? {
    guard !exercises.isEmpty else { return nil }
    await queue.turn.acquire()
    let names = exercises.map(\.name)
    let outcome: AppendOutcome
    if let staged = stagedWorkout, pendingSetLog == nil {
      outcome = appendToStage(names, markdown: staged.markdown)
    } else if let path = relativePath {
      outcome = await ExerciseAppender(vault: coordinator.vault).append(names: names, path: path)
      await refreshDocument()
    } else {
      await queue.turn.release()
      return nil
    }
    if case .appended(let index, let skipped) = outcome {
      storeTargets(for: exercises, startingAt: index, skipping: skipped)
    }
    await queue.turn.release()
    switch outcome {
    case .appended(let index, let skipped):
      pendingHeadings = []
      acknowledgement = skipped.isEmpty ? .idle : failed(nil, ExerciseAppender.skippedMessage(skipped))
      return index
    case .failed(let reason):
      pendingHeadings = exercises
      acknowledgement = .failed(
        EditNotice(commandID: nil, message: reason.message, digest: nil, retryable: true))
      return nil
    }
  }

  private func appendToStage(_ names: [String], markdown: String) -> AppendOutcome {
    let accepted = names.filter { ExerciseHeading.appending($0, to: markdown) != nil }
    guard let appended = ExerciseHeading.appendingAll(accepted, to: markdown),
      updateStagedMarkdown(appended.markdown)
    else { return .failed(.rejectedNames) }
    return .appended(index: appended.index, skipped: names.filter { !accepted.contains($0) })
  }

  private func storeTargets(
    for exercises: [NextWorkoutExercise], startingAt index: UInt32, skipping skipped: [String]
  ) {
    let appended = exercises.filter { !skipped.contains($0.name) }
    for (offset, exercise) in appended.enumerated() {
      if let text = exercise.target {
        setDefaults.setTarget(text, for: index + UInt32(offset))
      }
    }
    saveSession()
  }

}

extension ExerciseAppender {
  static func skippedMessage(_ names: [String]) -> String {
    "Some exercises weren't added because their names can't be headings: "
      + names.joined(separator: ", ") + "."
  }
}
