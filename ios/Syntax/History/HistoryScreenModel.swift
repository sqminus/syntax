import Foundation
import Observation

enum HistoryPhase: Equatable {
  case needsVault
  case loading
  case ready([HistoryRow])
  case failed(String)
}

/// Debug launch flag for UI tests. Release builds ignore it.
enum HistoryLaunch {
  static var opensFixtureHistory: Bool {
    #if DEBUG
      return previewValue() == "fixtures"
    #else
      return false
    #endif
  }

  #if DEBUG
    private static func previewValue() -> String? {
      let arguments = ProcessInfo.processInfo.arguments
      let flag = "-SYNTAX_HISTORY_PREVIEW"
      if let index = arguments.firstIndex(of: flag) {
        let next = index + 1
        if next < arguments.count {
          let value = arguments[next]
          if !value.isEmpty, !value.hasPrefix("-") {
            return value
          }
        }
      }
      let environment = ProcessInfo.processInfo.environment["SYNTAX_HISTORY_PREVIEW"]
      if let environment, !environment.isEmpty {
        return environment
      }
      return nil
    }
  #endif
}

@MainActor @Observable
final class HistoryScreenModel {
  let index: VaultWorkoutIndex
  private let followsSelection: Bool
  private var fixture: VaultWorkoutSnapshot?

  init(index: VaultWorkoutIndex? = nil) {
    followsSelection = index == nil
    self.index = index ?? VaultWorkoutIndex()
  }

  var snapshot: VaultWorkoutSnapshot? { fixture ?? index.snapshot }
  var workouts: [String: HistoryWorkout] { snapshot?.workouts ?? [:] }

  var phase: HistoryPhase {
    if let snapshot { return .ready(snapshot.rows) }
    if index.failed { return .failed(TrainCopy.folderAccessFailure) }
    return index.root != nil || HistoryLaunch.opensFixtureHistory ? .loading : .needsVault
  }

  func detail(id: String) -> HistoryDetail? {
    workouts[id].map(HistoryDetailModel.make)
  }

  func load(vaultURL: URL?) async {
    #if DEBUG
      if HistoryLaunch.opensFixtureHistory {
        guard fixture == nil else { return }
        let files = Self.bundledWorkoutFiles()
        fixture = await Task.detached(priority: .utility) {
          VaultWorkoutSnapshot(VaultHistoryReader.load(files: files))
        }.value
        return
      }
    #endif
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

  #if DEBUG
    private static func bundledWorkoutFiles() -> [URL] {
      let urls = Bundle.main.urls(forResourcesWithExtension: "md", subdirectory: "workouts") ?? []
      return urls.filter { $0.lastPathComponent.hasSuffix(".workout.md") }
    }
  #endif
}
