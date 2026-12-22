import Foundation

/// One vault edit. `readDigest` is the file revision captured when the bytes
/// were read. It is not a set id and it is not written into the workout file.
struct EditCommand: Equatable, Sendable {
  let id: UUID
  let relativePath: String
  let readDigest: String
  let mutation: WorkoutCommand
}

struct EditableRevision: Equatable, Sendable {
  let relativePath: String
  let text: String
  let digest: String
}

struct EditNotice: Equatable, Sendable {
  let commandID: UUID?
  let message: String
  let digest: String?
  /// The model can redo this step itself, so the notice offers Try Again.
  var retryable = false
}

/// A refused or unresolved edit. Reload and review never write the file.
struct EditHold: Equatable, Sendable {
  let commandID: UUID
  let relativePath: String
  let candidateText: String
  let currentText: String
  let currentDigest: String
  let message: String
}

enum EditAcknowledgement: Equatable, Error, Sendable {
  case idle
  case pending(EditNotice)
  case saved(EditNotice)
  case failed(EditNotice)
  case conflict(EditHold)
  case needsReview(EditHold)

  var isSaved: Bool {
    if case .saved = self {
      return true
    }
    return false
  }

  var commandID: UUID? {
    switch self {
    case .idle:
      return nil
    case .pending(let notice), .saved(let notice), .failed(let notice):
      return notice.commandID
    case .conflict(let hold), .needsReview(let hold):
      return hold.commandID
    }
  }

  var relativePath: String? {
    switch self {
    case .conflict(let hold), .needsReview(let hold):
      return hold.relativePath
    case .idle, .pending, .saved, .failed:
      return nil
    }
  }

  var statusContent: EditStatusContent {
    switch self {
    case .idle:
      return EditStatusContent(
        message: "",
        showsSaved: false,
        reloadTitle: nil,
        reviewTitle: nil,
        retryTitle: nil
      )
    case .pending(let notice):
      return EditStatusContent(
        message: notice.message,
        showsSaved: false,
        reloadTitle: notice.commandID == nil ? nil : EditCopy.reload,
        reviewTitle: nil,
        retryTitle: EditCopy.tryAgain
      )
    case .saved(let notice):
      return EditStatusContent(
        message: notice.message,
        showsSaved: true,
        reloadTitle: nil,
        reviewTitle: nil,
        retryTitle: nil
      )
    case .failed(let notice):
      return EditStatusContent(
        message: notice.message,
        showsSaved: false,
        reloadTitle: notice.commandID == nil ? nil : EditCopy.reload,
        reviewTitle: nil,
        retryTitle: notice.retryable ? EditCopy.tryAgain : nil,
        dismissTitle: EditCopy.dismiss
      )
    case .conflict(let hold), .needsReview(let hold):
      return EditStatusContent(
        message: hold.message,
        showsSaved: false,
        reloadTitle: EditCopy.reload,
        reviewTitle: EditCopy.review,
        retryTitle: nil
      )
    }
  }
}

struct EditStatusContent: Equatable, Sendable {
  let message: String
  let showsSaved: Bool
  let reloadTitle: String?
  let reviewTitle: String?
  let retryTitle: String?
  var dismissTitle: String?
}

enum EditCopy {
  static let saving = "Saving this set."
  static let saved = "Saved."
  static let notSaved = "Not saved."
  static let dismiss = "Dismiss"
  static let stillPending = "Not saved. This set is still pending."
  static let conflict =
    "This file changed. Reload it, or review the edit again. Nothing was overwritten."
  static let needsReview =
    "This file does not match the pending edit. Review it before changing anything."
  static let reload = "Reload"
  static let review = "Review again"
  static let tryAgain = "Try again"
  static let doneReviewing = "Done reviewing"
  static let pendingEdit = "Pending edit"
  static let editNotWritten = "The edit was not written."
  static let currentFile = "File on disk"
  static let reviewTitle = "Review edit"
}

protocol WorkoutTextEditing: Sendable {
  func candidate(markdown: String, mutation: WorkoutCommand) throws -> String
  func document(markdown: String) throws -> DocumentView
}

enum WorkoutDocumentError: Error {
  case unavailable
}

extension WorkoutTextEditing {
  func document(markdown: String) throws -> DocumentView {
    throw WorkoutDocumentError.unavailable
  }
}

struct SDKWorkoutTextEditor: WorkoutTextEditing, Sendable {
  func candidate(markdown: String, mutation: WorkoutCommand) throws -> String {
    try applyCommand(markdown: markdown, command: mutation).candidateMarkdown
  }

  func document(markdown: String) throws -> DocumentView {
    try parseDocument(markdown: markdown)
  }
}
