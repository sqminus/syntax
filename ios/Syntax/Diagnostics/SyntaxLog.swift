import Foundation
import os

/// Unified-log channels. Callers log error domains and codes, never vault content or names.
enum SyntaxLog {
  static let subsystem = "fitness.syntax.app"

  static let vault = Logger(subsystem: subsystem, category: "vault")
  static let healthKit = Logger(subsystem: subsystem, category: "healthKit")
  static let session = Logger(subsystem: subsystem, category: "session")
  static let watchConnectivity = Logger(subsystem: subsystem, category: "watchConnectivity")

  static func failure(_ logger: Logger, _ operation: StaticString, _ error: Error) {
    let error = error as NSError
    logger.error(
      "\(operation, privacy: .public) failed: \(error.domain, privacy: .public) \(error.code, privacy: .public)"
    )
  }
}
