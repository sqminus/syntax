import Foundation

/// The Claude Desktop / Cursor config that runs `syntax mcp` against this vault.
enum McpConfigSnippet {
  static let ubiquityMarker = "/Mobile Documents/"

  /// The phone's own path means nothing on a Mac. An iCloud vault maps to the same
  /// folder under the Mac's iCloud Drive; anything else gets a placeholder to edit.
  static func desktopPath(for vaultURL: URL?) -> String {
    guard let vaultURL else { return "/path/to/your/vault" }
    let path = vaultURL.standardizedFileURL.path
    if let range = path.range(of: ubiquityMarker) {
      return "/Users/YOU/Library/Mobile Documents/" + path[range.upperBound...]
    }
    return "/path/to/\(vaultURL.lastPathComponent)"
  }

  static func copyHint(vaultURL: URL?) -> String {
    let path = desktopPath(for: vaultURL)
    if path.hasPrefix("/Users/YOU/") { return "Replace YOU with your Mac username" }
    return "Set the vault path on your Mac"
  }

  static func make(vaultURL: URL?) -> String {
    let path = desktopPath(for: vaultURL)
    return """
      {
        "mcpServers": {
          "syntax": {
            "command": "syntax",
            "args": ["mcp"],
            "env": { "SYNTAX_VAULT": "\(escaped(path))" }
          }
        }
      }
      """
  }

  private static func escaped(_ text: String) -> String {
    text.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
  }
}

/// Reads and writes `<vault>/coach.md` through the vault's coordinated claims.
struct CoachFile: Sendable {
  static let relativePath = "coach.md"
  static let template = """
    # Coach

    ## Goals

    ## Injuries

    ## Equipment

    ## Schedule

    """

  enum Loaded: Equatable, Sendable {
    case existing(String, sha256: String)
    case missing
    case unavailable
  }

  let vault: VaultStore

  func load() async -> Loaded {
    switch await vault.read(relativePath: Self.relativePath) {
    case .success((let data, let sha256)):
      guard let text = String(data: data, encoding: .utf8) else { return .unavailable }
      return .existing(text, sha256: sha256)
    case .failure(.missingFolder):
      return .missing
    default:
      return .unavailable
    }
  }

  enum SaveOutcome {
    case saved(Loaded)
    case conflict
    case failed
  }

  func save(_ text: String, over loaded: Loaded) async -> Loaded? {
    guard case .saved(let saved) = await write(text, over: loaded) else { return nil }
    return saved
  }

  /// Replaces only the bytes that were loaded; an edit made elsewhere in between is a conflict.
  func write(_ text: String, over loaded: Loaded) async -> SaveOutcome {
    let contents = Data(text.utf8)
    let result: VaultCommitResult
    switch loaded {
    case .existing(_, let sha256):
      result = await vault.commit(
        relativePath: Self.relativePath, contents: contents, expectedSHA256: sha256)
    case .missing:
      result = await vault.create(relativePath: Self.relativePath, contents: contents)
    case .unavailable:
      return .failed
    }
    switch result {
    case .success(let confirmation): return .saved(.existing(text, sha256: confirmation.sha256))
    case .failure(.conflict): return .conflict
    default: return .failed
    }
  }
}
