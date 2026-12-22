import SwiftUI

extension ActiveWorkoutModel {
  var queuedExercises: [ExerciseRecord] {
    let exercises = document?.exercises ?? []
    guard !queue.order.isEmpty else { return exercises }
    let byIndex = Dictionary(uniqueKeysWithValues: exercises.map { ($0.index, $0) })
    let ordered = queue.order.compactMap { byIndex[$0] }
    guard ordered.count == exercises.count else { return exercises }
    return ordered
  }

  func applyArrangement(
    _ order: [UInt32], replacing expected: [UInt32], reduceMotion: Bool = false
  ) async -> Bool {
    await queue.turn.acquire()
    let actual = queuedExercises.map(\.index)
    guard actual == expected, Set(order) == Set(actual), order.count == actual.count else {
      await queue.turn.release()
      return false
    }
    let previous = queue.order
    queue.order = order
    let saved = saveSession() || isStaged
    if saved {
      withAnimation(reduceMotion ? nil : .snappy(duration: 0.25)) { objectWillChange.send() }
    } else {
      queue.order = previous
    }
    await queue.turn.release()
    return saved
  }

  func focusAfterDrop(from source: Int, to destination: Int) async {
    queue.willAttempt?()
    await queue.turn.acquire()
    applyDrop(from: source, to: destination)
    await queue.turn.release()
  }

  /// UI tests give each launch its own directory. Release builds ignore the
  /// variable so the process environment cannot redirect the session file.
  nonisolated static func resolveSessionRoot(_ sessionRoot: URL?) -> URL {
    if let sessionRoot { return sessionRoot }
    #if DEBUG
      if let value = ProcessInfo.processInfo.environment["SYNTAX_SESSION_ROOT"], !value.isEmpty {
        if value.hasPrefix("/") { return URL(fileURLWithPath: value) }
        return SessionRestore.defaultRoot().appending(path: value, directoryHint: .isDirectory)
      }
    #endif
    return SessionRestore.defaultRoot()
  }

  private func applyDrop(from source: Int, to destination: Int) {
    let exercises = queuedExercises
    guard let focus = exercises.firstIndex(where: { $0.index == draft.exerciseIndex }) else {
      return
    }
    let logged = Set(exercises.lazy.filter { !$0.sets.isEmpty }.map(\.index))
    guard
      let placed = QueueOrder.placement(
        order: exercises.map(\.index),
        logged: logged,
        from: source,
        to: destination,
        focus: focus
      )
    else { return }
    queue.order = placed.order
    selectExercise(placed.focus)
  }

  func commit(
    path: String,
    digest: String,
    mutation: WorkoutCommand,
    saving: String
  ) async {
    await queue.turn.acquire()
    await commitInTurn(path: path, digest: digest, mutation: mutation, saving: saving)
    await queue.turn.release()
  }
}
