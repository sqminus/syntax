import Foundation

enum VaultDirectory {
  static func isDirectory(_ url: URL) -> Bool {
    var directory = ObjCBool(false)
    let exists = FileManager.default.fileExists(atPath: url.path, isDirectory: &directory)
    return exists && directory.boolValue
  }

  static func ensure(
    _ url: URL,
    coordinator: any VaultFileCoordinating,
    gate: any VaultMutationGate
  ) async -> (kind: VaultFailureKind?, outcome: VaultCoordinationOutcome) {
    let box = VaultCaptureBox<VaultFailureKind>()
    let outcome = await coordinator.coordinate(.replace(url), gate: gate) { coordinated in
      do {
        try FileManager.default.createDirectory(
          at: coordinated, withIntermediateDirectories: true)
      } catch let error as NSError {
        // A sync provider can create the same folder between the check and this claim.
        guard !isDirectory(coordinated) else { return }
        box.set(vaultFailureKind(error))
      }
    }
    return (box.get(), outcome)
  }
}
