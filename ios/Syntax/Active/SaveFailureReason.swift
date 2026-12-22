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
      "Not saved. This folder is read-only, so Syntax can't write to it."
    case .accessLost:
      "Not saved. Syntax lost access to this folder. Choose it again in Settings."
    case .changedElsewhere:
      "Not saved. This file changed in another app. Try again to use the latest copy."
    case .timedOut:
      "Not saved. The folder took too long to respond. Check iCloud, then try again."
    case .cancelled:
      "Not saved. The save was interrupted. Try again."
    case .diskError:
      "Not saved. The file couldn't be written. Check free space, then try again."
    case .unreadable:
      "Not saved. Syntax couldn't read this workout file."
    case .rejectedNames:
      "Not saved. Those exercise names can't be written as headings."
    case .invalidInput(let detail):
      Self.invalidInputMessage(detail)
    case .unsupportedSyntax:
      "Not saved. This workout file has lines Syntax can't edit."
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
    guard let detail else {
      return "Not saved. Check the entered values and try again."
    }
    let trimmed = detail.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else {
      return "Not saved. Check the entered values and try again."
    }
    let ended = trimmed.hasSuffix(".") ? trimmed : trimmed + "."
    return "Not saved. \(ended)"
  }

  init?(_ result: VaultReadResult) {
    switch result {
    case .data: return nil
    case .readOnlyProvider: self = .readOnly
    case .staleBookmark, .missingFolder: self = .accessLost
    case .timedOut: self = .timedOut
    case .cancelled: self = .cancelled
    case .failed: self = .diskError
    }
  }

  init?(_ result: VaultCommitResult) {
    switch result {
    case .confirmed: return nil
    case .conflict, .unconfirmed: self = .changedElsewhere
    case .readOnlyProvider: self = .readOnly
    case .staleBookmark, .missingFolder: self = .accessLost
    case .timedOut: self = .timedOut
    case .cancelled, .interrupted: self = .cancelled
    case .failed: self = .diskError
    }
  }
}
