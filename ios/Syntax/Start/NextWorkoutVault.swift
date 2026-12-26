import Foundation

/// Reads and writes `next.md` through the open vault's coordinated claims.
struct NextWorkoutVault: Sendable {
  let vault: VaultStore

  struct Loaded: Equatable, Sendable {
    var file: NextWorkoutFile
    var sha256: String

    init?(data: Data, sha256: String) {
      guard let source = String(data: data, encoding: .utf8) else { return nil }
      let file = NextWorkoutFile.parse(source)
      guard !file.exercises.isEmpty else { return nil }
      self.file = file
      self.sha256 = sha256
    }
  }

  /// Nil when the file is absent, unreadable or lists no exercises.
  func load() async -> Loaded? {
    guard case .success((let data, let sha256)) = await vault.read(relativePath: path) else {
      return nil
    }
    return Loaded(data: data, sha256: sha256)
  }

  /// Replaces the file when it exists, so a reader never sees half a plan.
  func save(_ file: NextWorkoutFile) async -> Bool {
    let contents = Data(NextWorkoutFile.format(file).utf8)
    let result: VaultCommitResult
    switch await vault.read(relativePath: path) {
    case .success((_, let sha256)):
      result = await vault.commit(relativePath: path, contents: contents, expectedSHA256: sha256)
    case .failure(.missingFolder):
      result = await vault.create(relativePath: path, contents: contents)
    default:
      return false
    }
    if case .success = result { return true }
    return false
  }

  func clear(root: URL) async -> VaultDeleteResult {
    await vault.deleteNextWorkout(root: root)
  }

  private var path: String { NextWorkoutFile.relativePath }
}
