import Foundation

extension VaultStore {
  /// Opens a folder the app already owns: its Documents or its iCloud container.
  ///
  /// Security-scoped access is reserved for folders from the system picker. On
  /// a device, `startAccessingSecurityScopedResource()` returns false for the
  /// app's own folders, so this path neither asks for it nor saves a bookmark.
  /// The default folder is found again on the next launch, and any older
  /// bookmark is dropped so it cannot shadow that folder.
  func openContainerFolder(_ url: URL) async -> VaultOpenResult {
    await exclusively(cancelled: .failure(.cancelled)) {
      self.persistence.clear()
      return self.adoptContainer(url)
    }
  }

  func adoptContainer(_ url: URL) -> VaultOpenResult {
    var isDirectory: ObjCBool = false
    guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory),
      isDirectory.boolValue
    else {
      return .failure(.missingFolder)
    }
    let readOnly = Self.folderIsReadOnly(url)
    let session = VaultSession(kind: .internalContainer, root: url, writable: !readOnly)
    adopt(session)
    return .success(session)
  }
}

extension VaultAccessStore {
  /// Opens an app-owned folder without the picker's security-scoped grant.
  func openContainer(_ url: URL) async {
    selectionGeneration += 1
    let generation = selectionGeneration
    await store.noteUserSelection()
    let outcome = await store.openContainerFolder(url)
    await applyOpen(outcome, generation: generation)
  }
}
