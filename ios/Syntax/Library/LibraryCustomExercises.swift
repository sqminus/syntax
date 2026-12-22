import Foundation
import Observation

enum LibraryDeleteCopy {
  static let failed =
    "Not deleted. Syntax couldn't update the custom exercises in your vault. Try again."
}

/// Custom exercises read from the vault's `exercises.json`, as Library lists them.
@MainActor
@Observable
final class LibraryCustomExercises {
  private(set) var exercises: [CatalogExercise] = []

  func load(from vault: VaultStore?) async {
    exercises = await CustomExerciseStore.load(from: vault)
  }

  func delete(name: String, vault: VaultStore?) async -> HistoryDeleteOutcome {
    let deleter: (@Sendable (String) async -> Bool)? = vault.map { store in
      { name in await CustomExerciseStore.delete(name: name, in: store) }
    }
    return await delete(name: name, using: deleter)
  }

  /// Keeps the exercise listed unless `exercises.json` no longer has it.
  func delete(
    name: String, using deleter: (@Sendable (String) async -> Bool)?
  ) async -> HistoryDeleteOutcome {
    guard let deleter else { return .failed(HistoryDeleteCopy.noVault) }
    guard await deleter(name) else { return .failed(LibraryDeleteCopy.failed) }
    let id = CustomExerciseStore.identifier(for: name)
    let key = ExerciseCatalog.key(name)
    exercises.removeAll {
      let rowID = $0.catalogID ?? CustomExerciseStore.identifier(for: $0.name)
      return (!id.isEmpty && rowID == id) || ExerciseCatalog.key($0.name) == key
    }
    return .deleted
  }
}
