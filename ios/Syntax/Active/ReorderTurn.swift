import Foundation

/// Serializes a queue drop with an in-flight commit.
///
/// An actor method resumes other callers at every await, so a drop could read
/// the exercise list while a commit is still waiting on disk and then move an
/// exercise that commit is about to log. The flag stays set until release, and
/// later callers wait instead of entering.
actor ReorderTurn {
  private var busy = false
  private var waiters: [CheckedContinuation<Void, Never>] = []

  func acquire() async {
    if !busy {
      busy = true
      return
    }
    await withCheckedContinuation { continuation in
      waiters.append(continuation)
    }
  }

  func release() {
    guard let next = waiters.first else {
      busy = false
      return
    }
    waiters.removeFirst()
    next.resume()
  }
}

@MainActor
final class ExerciseQueueState {
  let turn = ReorderTurn()
  var order: [UInt32] = []
  /// Runs after a drop has entered and before it waits, so a caller can tell
  /// the attempt overlapped a commit that still owns the turn.
  var willAttempt: (() -> Void)?
}
