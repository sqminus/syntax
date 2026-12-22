import Foundation

enum VaultExportError: Error, Equatable {
  case noArchive
}

/// Zips the vault folder with the system archiver so iCloud and provider files are
/// read through file coordination, then copies the zip out of its short-lived location.
enum VaultExporter {
  static func exportZip(
    of root: URL,
    to directory: URL = FileManager.default.temporaryDirectory,
    date: Date = Date()
  ) throws -> URL {
    let scoped = root.startAccessingSecurityScopedResource()
    defer {
      if scoped { root.stopAccessingSecurityScopedResource() }
    }
    let destination = directory.appending(path: archiveName(date: date))
    var coordinationError: NSError?
    var copyError: Error?
    NSFileCoordinator().coordinate(
      readingItemAt: root, options: .forUploading, error: &coordinationError
    ) { zipped in
      do {
        try? FileManager.default.removeItem(at: destination)
        try FileManager.default.copyItem(at: zipped, to: destination)
      } catch {
        copyError = error
      }
    }
    if let error = coordinationError ?? copyError {
      SyntaxLog.failure(SyntaxLog.vault, "Vault export", error)
      throw error
    }
    guard FileManager.default.fileExists(atPath: destination.path) else {
      throw VaultExportError.noArchive
    }
    return destination
  }

  static func archiveName(date: Date) -> String {
    let day = date.formatted(.iso8601.year().month().day())
    return "Syntax Vault \(day).zip"
  }
}
