import Foundation
import SwiftUI

enum AppendOutcome: Equatable {
  case appended(index: UInt32, skipped: [String])
  case failed(SaveFailureReason)
}

/// Adds exercise headings to whatever the file holds now, not the copy last shown.
///
/// A heading is additive and the commit still checks the bytes it read, so a
/// file another app touched since the last read is safe to append to. Reusing
/// an older digest instead would refuse every add after one missed refresh.
struct ExerciseAppender {
  let vault: VaultStore

  func append(name: String, path: String) async -> AppendOutcome {
    await append(names: [name], path: path)
  }

  func append(names: [String], path: String, attempts: Int = 2) async -> AppendOutcome {
    let read = await vault.read(relativePath: path)
    guard case .success((let data, let digest)) = read else {
      return .failed(SaveFailureReason(read) ?? .unreadable)
    }
    guard let source = String(data: data, encoding: .utf8) else { return .failed(.unreadable) }
    let accepted = names.filter { ExerciseHeading.appending($0, to: source) != nil }
    guard let appended = ExerciseHeading.appendingAll(accepted, to: source) else {
      return .failed(.rejectedNames)
    }
    let bytes = Data(appended.markdown.utf8)
    let result = await vault.commit(relativePath: path, contents: bytes, expectedSHA256: digest)
    let skipped = names.filter { !accepted.contains($0) }
    if case .success = result { return .appended(index: appended.index, skipped: skipped) }
    if await landed(bytes, path: path) {
      return .appended(index: appended.index, skipped: skipped)
    }
    if case .failure(.conflict) = result, attempts > 1 {
      return await append(names: names, path: path, attempts: attempts - 1)
    }
    return .failed(SaveFailureReason(result) ?? .diskError)
  }

  // WHY: A provider can report an unconfirmed write that a second read shows did land.
  private func landed(_ bytes: Data, path: String) async -> Bool {
    guard case .success((let current, _)) = await vault.read(relativePath: path) else { return false }
    return current == bytes
  }
}

private struct WorkoutVaultKey: EnvironmentKey {
  static let defaultValue: VaultStore? = nil
}

extension EnvironmentValues {
  var workoutVault: VaultStore? {
    get { self[WorkoutVaultKey.self] }
    set { self[WorkoutVaultKey.self] = newValue }
  }
}
