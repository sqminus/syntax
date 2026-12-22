/// Process-death points on the journal and file-commit path.
///
/// A test arms one boundary. The production app does not install a hook, and
/// release builds do not call one.
enum CommitFaultBoundary: String, Sendable, Equatable {
  case beforeJournalWrite
  case afterJournalWrite
  case beforeFileReplace
  case afterFileReplace
  case beforeConfirm
}

/// Raised only when a test hook aborts a commit. This is not a saved edit.
struct CommitFault: Error, Equatable, Sendable {
  let boundary: CommitFaultBoundary
}

/// Test-only seam. A nil hook is inert.
protocol CommitFaultInjecting: Sendable {
  /// Returns a fault when the commit should stop at this boundary.
  func fault(at boundary: CommitFaultBoundary) -> CommitFault?
}
