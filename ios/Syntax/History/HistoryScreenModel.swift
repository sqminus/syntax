import Foundation
import Observation

enum HistoryPhase: Equatable {
  case needsVault
  case loading
  case ready([HistoryRow])
  case failed(String)
}

@MainActor @Observable
final class HistoryScreenModel {
  let index: VaultWorkoutIndex
  private let followsSelection: Bool

  init(index: VaultWorkoutIndex? = nil) {
    followsSelection = index == nil
    self.index = index ?? VaultWorkoutIndex()
  }

  var snapshot: VaultWorkoutSnapshot? { index.snapshot }
  var workouts: [String: HistoryWorkout] { snapshot?.workouts ?? [:] }

  var phase: HistoryPhase {
    if let snapshot { return .ready(snapshot.rows) }
    if index.failed { return .failed(TrainCopy.folderAccessFailure) }
    return index.root != nil ? .loading : .needsVault
  }

  func detail(id: String) -> HistoryDetail? {
    workouts[id].map(HistoryDetailModel.make)
  }

  func load(vaultURL: URL?) async {
    if followsSelection, index.root != vaultURL { index.select(vaultURL) }
    guard index.root == vaultURL else { return }
    await index.refresh()
  }

  func delete(fileName: String, vaultURL: URL?, vault: VaultStore?) async -> HistoryDeleteOutcome {
    let deleter: HistoryWorkoutDeleter? = vault.map { store in
      { path, root in await store.deleteWorkout(relativePath: path, root: root) }
    }
    return await delete(fileName: fileName, vaultURL: vaultURL, using: deleter)
  }

  /// Keeps the workout listed unless the file is gone from the vault.
  func delete(
    fileName: String, vaultURL: URL?, using deleter: HistoryWorkoutDeleter?
  ) async -> HistoryDeleteOutcome {
    guard let vaultURL, let deleter else {
      return .failed(HistoryDeleteCopy.noVault)
    }
    guard index.root == vaultURL else { return .failed(HistoryDeleteCopy.noVault) }
    let session = index.sessionID
    let result = await deleter("workouts/\(fileName)", vaultURL)
    if let message = HistoryDeleteCopy.message(for: result) {
      return .failed(message)
    }
    await index.removeOptimistically(fileName, session: session)
    return .deleted
  }
}
