import Combine
import Foundation

struct VaultSummary: Equatable, Sendable {
  let workoutCount: Int
  let planCount: Int
  let hasSettings: Bool
  let routineNames: [String]
}

enum VaultInspectionState: Equatable {
  case idle
  case scanning
  case ready(VaultSummary)
  case failed(String)
}

@MainActor
final class VaultAccessStore: ObservableObject {
  @Published private(set) var selectedVaultURL: URL? {
    didSet { workoutIndex?.select(selectedVaultURL) }
  }
  @Published private(set) var accessMessage: String?
  @Published private(set) var inspectionState: VaultInspectionState = .idle

  let store: VaultStore
  var selectionGeneration = 0
  var pendingAccess: Task<Void, Never>?
  private let opensDefaultVault: Bool
  private let workoutIndex: VaultWorkoutIndex?

  init(
    store: VaultStore? = nil, opensDefaultVault: Bool = false,
    workoutIndex: VaultWorkoutIndex? = nil
  ) {
    self.workoutIndex = workoutIndex
    self.opensDefaultVault = opensDefaultVault
    self.store =
      store
      ?? VaultStore(
        bookmarks: SecurityScopedBookmarkClient(),
        coordinator: SystemVaultFileCoordinator(),
        persistence: UserDefaultsVaultBookmarkPersistence(),
        clock: SystemVaultClock()
      )
    #if DEBUG && targetEnvironment(simulator)
      if SimulatorRun.simulatorRunRoot != nil {
        let generation = selectionGeneration
        pendingAccess = Task {
          let outcome = await self.store.openInternal()
          await self.applyOpen(outcome, generation: generation)
        }
        return
      }
    #endif
    pendingAccess = Task { await self.restoreSavedBookmark() }
  }

  /// Waits for the in-flight restore or folder choice, including inspection.
  func awaitCurrentAccess() async {
    await pendingAccess?.value
  }

  func select(_ result: Result<[URL], Error>) {
    switch result {
    case .success(let urls):
      guard let url = urls.first else { return }
      pendingAccess = Task { await self.finishSelection(.selected(url)) }
    case .failure(let error):
      let nsError = error as NSError
      guard nsError.code != NSUserCancelledError else { return }
      noteFolderAccessFailure()
    }
  }

  func noteFolderAccessFailure() {
    accessMessage = TrainCopy.folderAccessFailure
    if selectedVaultURL == nil {
      inspectionState = .idle
    }
  }

  private func finishSelection(_ selection: VaultPickerSelection) async {
    selectionGeneration += 1
    let generation = selectionGeneration
    await store.noteUserSelection()
    let outcome = await store.openExternal(selection)
    guard generation == selectionGeneration else { return }
    await applyOpen(outcome, generation: generation)
  }

  private func restoreSavedBookmark() async {
    let generation = selectionGeneration
    guard let outcome = await store.restoreExternal() else {
      if opensDefaultVault, generation == selectionGeneration {
        await openDefaultVault()
      }
      return
    }
    guard generation == selectionGeneration else { return }
    await applyOpen(outcome, generation: generation)
  }

  func openDefaultVault(
    resolve: @escaping @Sendable () throws -> URL = { try DefaultVaultFolder.resolve() }
  ) async {
    let generation = selectionGeneration
    let resolved = await Task.detached(priority: .userInitiated) { try? resolve() }.value
    guard generation == selectionGeneration, selectedVaultURL == nil else { return }
    guard let resolved else {
      noteFolderAccessFailure()
      return
    }
    await openContainer(resolved)
  }

  /// Shows a readable vault, including a read-only provider.
  ///
  /// A failed external open does not create the internal vault. An expired
  /// bookmark, missing permission, or missing folder returns to the unselected
  /// screen, which offers Choose a vault.
  func applyOpen(_ outcome: VaultOpenResult, generation: Int) async {
    guard generation == selectionGeneration else { return }
    switch outcome {
    case .success(let session):
      selectedVaultURL = session.root
      accessMessage = nil
      await inspectOpen(session.root, generation: generation)
    case .failure(.cancelled):
      break
    case .failure(.staleBookmark), .failure(.missingFolder):
      await presentAccessFailure(generation: generation)
    case .failure:
      accessMessage = TrainCopy.folderAccessFailure
      if selectedVaultURL == nil {
        inspectionState = .idle
      }
    }
  }

  private func presentAccessFailure(generation: Int) async {
    guard generation == selectionGeneration else { return }
    let dropSession = selectedVaultURL != nil
    selectedVaultURL = nil
    accessMessage = TrainCopy.folderAccessFailure
    inspectionState = .idle
    if dropSession {
      await store.close()
    }
  }

  /// Re-counts the open vault after a workout or routine is written, keeping
  /// the current summary on screen until the new one is ready.
  @discardableResult
  func refreshSummary() async -> Bool {
    guard let url = selectedVaultURL, case .ready = inspectionState else { return false }
    let generation = selectionGeneration
    let count = await workoutIndex?.workoutCount()
    guard case .success(let summary) = await store.inspectOpenVault(workoutCount: count),
      generation == selectionGeneration, selectedVaultURL == url, !Task.isCancelled
    else { return false }
    inspectionState = .ready(summary)
    Task { await CalendarPublisher.shared.refresh(store) }
    return true
  }

  /// Reads the open vault through `VaultStore`. The screen does not decide
  /// whether the folder exists and does not parse Markdown.
  ///
  /// With a workout index, routines and settings are inspected while the index
  /// lists `workouts/`, so Train is ready before a large vault is counted.
  private func inspectOpen(_ url: URL, generation: Int) async {
    inspectionState = .scanning
    workoutIndex?.prefetch()
    let provisional = workoutIndex.map { $0.knownWorkoutCount ?? 0 }
    let result = await store.inspectOpenVault(workoutCount: provisional)
    guard generation == selectionGeneration, selectedVaultURL == url else { return }
    switch result {
    case .success(let summary):
      inspectionState = .ready(summary)
      await settleWorkoutCount(summary, url: url, generation: generation)
    case .failure(.missingFolder), .failure(.staleBookmark):
      await presentAccessFailure(generation: generation)
    case .failure(.cancelled):
      break
    case .failure:
      inspectionState = .failed(TrainCopy.folderAccessFailure)
    }
  }

  private func settleWorkoutCount(_ summary: VaultSummary, url: URL, generation: Int) async {
    guard let workoutIndex, let count = await workoutIndex.workoutCount(),
      count != summary.workoutCount, generation == selectionGeneration,
      selectedVaultURL == url, inspectionState == .ready(summary)
    else { return }
    inspectionState = .ready(
      VaultSummary(
        workoutCount: count, planCount: summary.planCount, hasSettings: summary.hasSettings,
        routineNames: summary.routineNames))
  }
}
