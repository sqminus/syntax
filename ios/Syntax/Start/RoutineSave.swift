import Foundation

enum RoutineSaveCopy {
  static let title = String(localized: "Save as routine")
  static let nameField = String(localized: "Name")
  static let save = String(localized: "Save")
  static let cancel = String(localized: "Cancel")
  static let ok = String(localized: "OK")
  static let failureTitle = String(localized: "Could not save")
  static let savedTitle = String(localized: "Routine saved")
  static let replaceTitle = String(localized: "Replace existing routine?")
  static let replace = String(localized: "Replace")
  static let needsName = String(localized: "Enter a name.")
  static let noExercises = String(localized: "This workout has no exercises to save.")
  static let exists = String(localized: "A routine with that name already exists.")
  static let changed = String(localized: "The routine changed. Open Save as routine again to review the replacement.")
  static let failed = String(localized: "Could not save that routine.")

  static func saved(_ slug: String) -> String { "Saved as \(slug)." }
}

enum RoutineSaveRequest {
  case create(name: String, exercises: [NextWorkoutExercise])
  case replace(RoutineReplacement)
}

struct RoutineReplacement: Equatable {
  fileprivate let write: RoutineFileWrite
  fileprivate let digest: String
  fileprivate let root: URL
}

enum RoutineSaveOutcome: Equatable {
  case saved(slug: String)
  case conflict(RoutineReplacement)
  case failed(String)

  var title: String {
    switch self {
    case .saved: RoutineSaveCopy.savedTitle
    case .conflict: RoutineSaveCopy.replaceTitle
    case .failed: RoutineSaveCopy.failureTitle
    }
  }

  var message: String {
    switch self {
    case .saved(let slug): RoutineSaveCopy.saved(slug)
    case .conflict: RoutineSaveCopy.exists
    case .failed(let message): message
    }
  }
}

enum RoutineSave {
  static func perform(_ request: RoutineSaveRequest, vault: VaultStore?) async -> RoutineSaveOutcome
  {
    switch request {
    case .create(let name, let exercises):
      await save(name: name, exercises: exercises, vault: vault)
    case .replace(let replacement):
      await replace(replacement, vault: vault)
    }
  }

  static func save(
    name: String, exerciseNames: [String], vault: VaultStore?
  ) async -> RoutineSaveOutcome {
    await save(
      name: name, write: RoutineFile.write(name: name, exerciseNames: exerciseNames), vault: vault)
  }

  static func save(
    name: String, exercises: [NextWorkoutExercise], vault: VaultStore?
  ) async -> RoutineSaveOutcome {
    await save(name: name, write: RoutineFile.write(name: name, exercises: exercises), vault: vault)
  }

  static func replace(_ replacement: RoutineReplacement, vault: VaultStore?) async
    -> RoutineSaveOutcome
  {
    guard let vault else {
      return .failed(RoutineSaveCopy.failed)
    }
    let write = replacement.write
    guard
      case .success((let bytes, let digest)) = await vault.read(
        relativePath: write.relativePath, root: replacement.root)
    else { return .failed(RoutineSaveCopy.failed) }
    guard digest == replacement.digest else { return .failed(RoutineSaveCopy.changed) }
    guard let existing = String(data: bytes, encoding: .utf8) else {
      return .failed(RoutineSaveCopy.failed)
    }
    let markdown = RoutineFile.preservingTargets(from: existing, in: write.markdown)
    let result = await vault.commit(
      relativePath: write.relativePath, contents: Data(markdown.utf8),
      expectedSHA256: replacement.digest, root: replacement.root)
    switch result {
    case .success: return .saved(slug: write.slug)
    case .failure(.conflict): return .failed(RoutineSaveCopy.changed)
    default: return .failed(RoutineSaveCopy.failed)
    }
  }

  private static func save(
    name: String, write: RoutineFileWrite?, vault: VaultStore?
  ) async -> RoutineSaveOutcome {
    guard let vault, let root = await vault.openRoot() else {
      return .failed(RoutineSaveCopy.failed)
    }
    guard !RoutineFile.slug(name).isEmpty else { return .failed(RoutineSaveCopy.needsName) }
    guard let write else { return .failed(RoutineSaveCopy.noExercises) }
    let result = await vault.create(
      relativePath: write.relativePath, contents: Data(write.markdown.utf8), root: root)
    switch result {
    case .success: return .saved(slug: write.slug)
    case .failure(.conflict(_, let digest)):
      return .conflict(RoutineReplacement(write: write, digest: digest, root: root))
    default: return .failed(RoutineSaveCopy.failed)
    }
  }
}
