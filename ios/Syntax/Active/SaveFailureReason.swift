import Foundation

/// Why a vault write did not land, in words a person can act on.
enum SaveFailureReason: Equatable, Sendable {
  case readOnly
  case accessLost
  case changedElsewhere
  case timedOut
  case cancelled
  case diskError
  case unreadable
  case rejectedNames
  case invalidInput(String? = nil)
  case unsupportedSyntax

  var message: String {
    switch self {
    case .readOnly:
      "Folder is read-only."
    case .accessLost:
      "Folder access lost. Choose it again in Settings."
    case .changedElsewhere:
      "File changed elsewhere."
    case .timedOut:
      "Folder timed out."
    case .cancelled:
      "Save interrupted."
    case .diskError:
      "Couldn't write file."
    case .unreadable:
      "Couldn't read workout file."
    case .rejectedNames:
      "Invalid exercise names."
    case .invalidInput(let detail):
      Self.invalidInputMessage(detail)
    case .unsupportedSyntax:
      "Unsupported workout syntax."
    }
  }

  init?(editorError error: Error) {
    guard let boundary = error as? BoundaryError else { return nil }
    switch boundary {
    case .UnsupportedSyntax:
      self = .unsupportedSyntax
    case .Validation(_, let message), .InternalFailure(let message):
      let trimmed = message.trimmingCharacters(in: .whitespacesAndNewlines)
      self = .invalidInput(trimmed.isEmpty ? nil : trimmed)
    }
  }

  private static func invalidInputMessage(_ detail: String?) -> String {
    guard let trimmed = detail?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty
    else { return "Invalid input." }
    return trimmed.hasSuffix(".") ? trimmed : trimmed + "."
  }

  init?<Value>(_ result: Result<Value, VaultError>) {
    guard case .failure(let error) = result else { return nil }
    switch error {
    case .conflict, .unconfirmed: self = .changedElsewhere
    case .readOnlyProvider: self = .readOnly
    case .staleBookmark, .missingFolder: self = .accessLost
    case .timedOut: self = .timedOut
    case .cancelled, .interrupted: self = .cancelled
    case .failed: self = .diskError
    }
  }
}
