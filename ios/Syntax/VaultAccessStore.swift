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
  @Published private(set) var activePreviewPath: String?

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
      if SnapshotLaunch.simulatorRunRoot != nil {
        let generation = selectionGeneration
        pendingAccess = Task {
          let outcome = await self.store.openInternal()
          await self.applyOpen(outcome, generation: generation)
        }
        return
      }
    #endif
    #if DEBUG
      if let fixture = SnapshotLaunch.fixtureVault {
        pendingAccess = Task { await self.openContainer(fixture) }
        return
      }
      if let preview = Self.screenshotPreview() {
        applyPreview(preview)
        return
      }
    #endif
    LocalVaultFolder.discardSavedBookmarkIfRequested()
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
    case .opened(let session), .readOnlyProvider(let session):
      selectedVaultURL = session.root
      accessMessage = nil
      await inspectOpen(session.root, generation: generation)
    case .cancelled:
      break
    case .staleBookmark, .missingFolder:
      await presentAccessFailure(generation: generation)
    case .timedOut, .failed:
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
    guard case .summary(let summary) = await store.inspectOpenVault(workoutCount: count),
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
    case .summary(let summary):
      inspectionState = .ready(summary)
      await settleWorkoutCount(summary, url: url, generation: generation)
    case .missingFolder, .staleBookmark:
      await presentAccessFailure(generation: generation)
    case .cancelled:
      break
    case .readOnlyProvider, .timedOut, .failed:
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

  #if DEBUG
    private func inspectPreview(_ url: URL) {
      inspectionState = .scanning
      Task {
        do {
          let count = await workoutIndex?.workoutCount()
          let summary = try await Task.detached(priority: .utility) {
            try VaultScanner.inspect(url, workoutCount: count)
          }.value
          guard self.selectedVaultURL == url else { return }
          self.inspectionState = .ready(summary)
        } catch {
          guard self.selectedVaultURL == url else { return }
          self.inspectionState = .failed(TrainCopy.folderAccessFailure)
        }
      }
    }
  #endif

  #if DEBUG
    private static func screenshotPreview() -> String? {
      let arguments = ProcessInfo.processInfo.arguments
      let flag = "-SYNTAX_TRAIN_PREVIEW"
      if let index = arguments.firstIndex(of: flag) {
        let next = index + 1
        if next < arguments.count {
          let value = arguments[next]
          if !value.isEmpty, !value.hasPrefix("-") {
            return value
          }
        }
      }
      let environment = ProcessInfo.processInfo.environment["SYNTAX_TRAIN_PREVIEW"]
      if let environment, !environment.isEmpty {
        return environment
      }
      return nil
    }

    private func applyPreview(_ name: String) {
      switch name {
      case "selected":
        loadPreviewVault(includeSettings: true)
      case "selected-no-settings":
        loadPreviewVault(includeSettings: false)
      case "failure":
        accessMessage = TrainCopy.folderAccessFailure
      case "active":
        Task { await openActivePreview() }
      default:
        break
      }
    }

    private func openActivePreview() async {
      do {
        let url = try Self.makeActiveVault()
        let outcome = await store.openContainerFolder(url)
        guard case .opened = outcome else {
          accessMessage = TrainCopy.folderAccessFailure
          return
        }
        selectedVaultURL = url
        accessMessage = nil
        let count = await workoutIndex?.workoutCount()
        inspectionState = .ready(try VaultScanner.inspect(url, workoutCount: count))
        activePreviewPath = "workouts/active-session.workout.md"
      } catch {
        accessMessage = TrainCopy.folderAccessFailure
      }
    }

    private static func makeActiveVault() throws -> URL {
      let root = FileManager.default.temporaryDirectory.appending(
        path: "Active Session Vault",
        directoryHint: .isDirectory
      )
      if FileManager.default.fileExists(atPath: root.path) {
        try FileManager.default.removeItem(at: root)
      }
      let workouts = root.appending(path: "workouts", directoryHint: .isDirectory)
      let programs = root.appending(path: "programs", directoryHint: .isDirectory)
      try FileManager.default.createDirectory(at: workouts, withIntermediateDirectories: true)
      try FileManager.default.createDirectory(at: programs, withIntermediateDirectories: true)
      try Data(activeSession.utf8).write(
        to: workouts.appending(path: "active-session.workout.md")
      )
      try Data("name only\n".utf8).write(to: programs.appending(path: "sample-push.md"))
      try Data("units: kg\n".utf8).write(to: root.appending(path: "preferences.md"))
      return root
    }

    private static let activeSession = """
      # 2026-11-20 Active Session

      ## Bench Press
      - 60kg × 5

      ## Easy Run
      - 5km × 25:00

      ---
      *syntax*

      """

    private func loadPreviewVault(includeSettings: Bool) {
      do {
        let url = try Self.makePreviewVault(includeSettings: includeSettings)
        selectedVaultURL = url
        accessMessage = nil
        inspectPreview(url)
      } catch {
        accessMessage = TrainCopy.folderAccessFailure
      }
    }

    private static func makePreviewVault(includeSettings: Bool) throws -> URL {
      switch screenshotPreview() {
      case "selected", "selected-no-settings":
        break
      default:
        throw CocoaError(.fileWriteNoPermission)
      }
      let root = FileManager.default.temporaryDirectory.appending(
        path: "Sample Vault",
        directoryHint: .isDirectory
      )
      if FileManager.default.fileExists(atPath: root.path) {
        try FileManager.default.removeItem(at: root)
      }
      let workouts = root.appending(path: "workouts", directoryHint: .isDirectory)
      let programs = root.appending(path: "programs", directoryHint: .isDirectory)
      try FileManager.default.createDirectory(at: workouts, withIntermediateDirectories: true)
      try FileManager.default.createDirectory(at: programs, withIntermediateDirectories: true)
      try Data().write(to: workouts.appending(path: "one.workout.md"))
      try Data().write(to: workouts.appending(path: "two.workout.md"))
      try Data("name only\n".utf8).write(to: programs.appending(path: "sample-push.md"))
      if includeSettings {
        try Data("units: kg\n".utf8).write(to: root.appending(path: "preferences.md"))
      }
      return root
    }
  #endif
}
