import Foundation
import Observation

/// Removes `programs/<slug>.md` under a vault root.
typealias TrainRoutineDeleter =
  @Sendable (_ relativePath: String, _ root: URL) async -> VaultDeleteResult

/// Routines shown on Train: the vault scan plus any saved since, minus any deleted since.
@MainActor
@Observable
final class TrainRoutineStore {
  private(set) var saved: [String] = []
  private(set) var deleted: Set<String> = []
  private(set) var revision = 0

  func listed(_ scanned: [String]) -> [String] {
    var seen = deleted
    var names: [String] = []
    for name in scanned + saved where seen.insert(name).inserted {
      names.append(name)
    }
    return names.sorted()
  }

  func remember(_ slug: String) {
    revision += 1
    deleted.remove(slug)
    guard !saved.contains(slug) else { return }
    saved.append(slug)
  }

  func reset() {
    saved = []
    deleted = []
    revision += 1
  }

  func reload(using scan: () async -> Bool) async {
    let before = revision
    guard await scan(), before == revision else { return }
    reset()
  }

  func delete(_ slug: String, vaultURL: URL?, vault: VaultStore?) async -> HistoryDeleteOutcome {
    let deleter: TrainRoutineDeleter? = vault.map { store in
      { path, root in await store.deleteRoutine(relativePath: path, root: root) }
    }
    return await delete(slug, vaultURL: vaultURL, using: deleter)
  }

  /// Keeps the routine listed unless its file is gone from the vault.
  func delete(
    _ slug: String, vaultURL: URL?, using deleter: TrainRoutineDeleter?
  ) async -> HistoryDeleteOutcome {
    guard let vaultURL, let deleter else {
      return .failed(HistoryDeleteCopy.noVault)
    }
    let result = await deleter("programs/\(slug).md", vaultURL)
    if let message = HistoryDeleteCopy.message(for: result) {
      return .failed(message)
    }
    saved.removeAll { $0 == slug }
    deleted.insert(slug)
    revision += 1
    return .deleted
  }
}
