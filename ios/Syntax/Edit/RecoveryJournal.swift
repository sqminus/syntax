import CryptoKit
import Foundation

/// App-local record of one interrupted edit. This is not a workout and it is
/// not a second vault. The entry is deleted once the command is resolved.
struct RecoveryJournalEntry: Codable, Equatable, Sendable {
  let commandID: UUID
  let relativePath: String
  let beforeDigest: String
  let afterDigest: String
  let candidateText: String
  /// When set, recovery must not write `candidateText` again.
  var discarded: Bool
  /// When set, the command creates a file that did not exist.
  var createsFile: Bool
  var creationRoot: URL?

  private enum CodingKeys: String, CodingKey {
    case commandID
    case relativePath
    case beforeDigest
    case afterDigest
    case candidateText
    case discarded
    case createsFile
    case creationRoot
  }

  init(
    commandID: UUID,
    relativePath: String,
    beforeDigest: String,
    afterDigest: String,
    candidateText: String,
    discarded: Bool = false,
    createsFile: Bool = false,
    creationRoot: URL? = nil
  ) {
    self.commandID = commandID
    self.relativePath = relativePath
    self.beforeDigest = beforeDigest
    self.afterDigest = afterDigest
    self.candidateText = candidateText
    self.discarded = discarded
    self.createsFile = createsFile
    self.creationRoot = creationRoot
  }

  init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    commandID = try container.decode(UUID.self, forKey: .commandID)
    relativePath = try container.decode(String.self, forKey: .relativePath)
    beforeDigest = try container.decode(String.self, forKey: .beforeDigest)
    afterDigest = try container.decode(String.self, forKey: .afterDigest)
    candidateText = try container.decode(String.self, forKey: .candidateText)
    discarded = try container.decodeIfPresent(Bool.self, forKey: .discarded) ?? false
    createsFile = try container.decodeIfPresent(Bool.self, forKey: .createsFile) ?? false
    creationRoot = try container.decodeIfPresent(URL.self, forKey: .creationRoot)
  }

  func encode(to encoder: Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encode(commandID, forKey: .commandID)
    try container.encode(relativePath, forKey: .relativePath)
    try container.encode(beforeDigest, forKey: .beforeDigest)
    try container.encode(afterDigest, forKey: .afterDigest)
    try container.encode(candidateText, forKey: .candidateText)
    if discarded {
      try container.encode(true, forKey: .discarded)
    }
    try container.encodeIfPresent(creationRoot, forKey: .creationRoot)
    if createsFile {
      try container.encode(true, forKey: .createsFile)
    }
  }
}

enum RecoveryJournalError: Error, Equatable {
  case invalidKey
}

protocol RecoveryJournalStoring: Sendable {
  func write(_ entry: RecoveryJournalEntry, vaultKey: String) throws
  func entries(vaultKey: String) throws -> [RecoveryJournalEntry]
  func delete(commandID: UUID, vaultKey: String) throws
}

struct FileRecoveryJournal: RecoveryJournalStoring, Sendable {
  let root: URL

  static func defaultRoot(fileManager: FileManager = .default) -> URL {
    #if DEBUG && targetEnvironment(simulator)
      if let run = SnapshotLaunch.simulatorRunRoot {
        return run.appending(path: "journal", directoryHint: .isDirectory)
      }
    #endif
    let base = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
    let container = base ?? fileManager.temporaryDirectory
    return container.appending(path: "Syntax/RecoveryJournal", directoryHint: .isDirectory)
  }

  func write(_ entry: RecoveryJournalEntry, vaultKey: String) throws {
    let directory = try directory(vaultKey: vaultKey)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let data = try JSONEncoder().encode(entry)
    try data.write(to: file(for: entry.commandID, in: directory), options: .atomic)
  }

  func entries(vaultKey: String) throws -> [RecoveryJournalEntry] {
    let directory = try directory(vaultKey: vaultKey)
    var isDirectory: ObjCBool = false
    guard FileManager.default.fileExists(atPath: directory.path, isDirectory: &isDirectory),
      isDirectory.boolValue
    else {
      return []
    }
    let urls = try FileManager.default.contentsOfDirectory(
      at: directory,
      includingPropertiesForKeys: [.isRegularFileKey],
      options: [.skipsHiddenFiles]
    )
    var parsed: [RecoveryJournalEntry] = []
    for url in urls where url.pathExtension == "json" {
      let data = try Data(contentsOf: url)
      parsed.append(try JSONDecoder().decode(RecoveryJournalEntry.self, from: data))
    }
    return parsed
  }

  func delete(commandID: UUID, vaultKey: String) throws {
    let file = try file(for: commandID, vaultKey: vaultKey)
    guard FileManager.default.fileExists(atPath: file.path) else {
      return
    }
    try FileManager.default.removeItem(at: file)
  }

  private func file(for commandID: UUID, vaultKey: String) throws -> URL {
    try file(for: commandID, in: directory(vaultKey: vaultKey))
  }

  private func file(for commandID: UUID, in directory: URL) -> URL {
    directory.appending(path: commandID.uuidString + ".json")
  }

  private func directory(vaultKey: String) throws -> URL {
    let pattern = "^[A-Za-z0-9-]{1,80}$"
    guard vaultKey.range(of: pattern, options: .regularExpression) != nil else {
      throw RecoveryJournalError.invalidKey
    }
    return root.appending(path: vaultKey, directoryHint: .isDirectory)
  }
}

enum FileDigest {
  static func sha256(_ data: Data) -> String {
    SHA256.hash(data: data).map { byte in
      String(format: "%02x", byte)
    }.joined()
  }
}
