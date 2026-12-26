import Foundation

enum SimulatorRun {
  #if DEBUG && targetEnvironment(simulator)
    /// A UI test can reopen its own sandbox after a language relaunch. Accept
    /// only a UUID, never an external folder or a path to an existing vault.
    static let simulatorRunRoot: URL? = {
      guard let token = ProcessInfo.processInfo.environment["SYNTAX_SIMULATOR_RUN"],
        let id = UUID(uuidString: token)
      else { return nil }
      return FileManager.default.temporaryDirectory
        .appending(path: "SyntaxUITests", directoryHint: .isDirectory)
        .appending(path: id.uuidString, directoryHint: .isDirectory)
    }()
  #endif
}
