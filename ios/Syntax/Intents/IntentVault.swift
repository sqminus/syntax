import Foundation

/// Opens the vault the app last used, for an intent that can run before any screen does.
///
/// A saved folder bookmark wins; without one the default folder is used, as on
/// a first launch. A bookmark that no longer resolves is an error, never a
/// reason to fall back to a different vault.
struct IntentVault: Sendable {
  let store: VaultStore
  let root: URL

  static func open(
    store: VaultStore = VaultStore(),
    resolveDefault: @Sendable () throws -> URL = { try DefaultVaultFolder.resolve() }
  ) async throws -> Self {
    let outcome: VaultOpenResult
    if let restored = await store.restoreExternal() {
      outcome = restored
    } else {
      guard let url = try? resolveDefault() else { throw IntentError.noVault }
      outcome = await store.adoptContainer(url)
    }
    switch outcome {
    case .opened(let session), .readOnlyProvider(let session):
      return Self(store: store, root: session.root)
    case .cancelled, .staleBookmark, .missingFolder, .timedOut, .failed:
      throw IntentError.noVault
    }
  }

  /// Runs `body` with the vault open and always releases folder access afterwards.
  static func using<T: Sendable>(
    _ body: @Sendable (Self) async throws -> T
  ) async throws -> T {
    let vault = try await open()
    do {
      let value = try await body(vault)
      await vault.store.close()
      return value
    } catch {
      await vault.store.close()
      throw error
    }
  }

  func workouts(limit: Int? = nil) async -> [HistoryWorkout] {
    let root = root
    if let limit, let recent = await VaultWorkoutIndex.recentFromApp(root: root, limit: limit) {
      return recent
    }
    return await Task.detached(priority: .userInitiated) {
      (try? VaultHistoryReader.loadVault(root, limit: limit)) ?? []
    }.value
  }
}

enum IntentError: Error, Equatable, CustomLocalizedStringResourceConvertible {
  case noVault
  case noExercises
  case saveFailed

  var localizedStringResource: LocalizedStringResource {
    switch self {
    case .noVault: "Syntax could not open your workout folder. Open Syntax to choose it again."
    case .noExercises: "Add at least one exercise."
    case .saveFailed: "Syntax could not save Up Next."
    }
  }
}
