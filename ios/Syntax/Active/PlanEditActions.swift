import Foundation

struct PlanEditActions {
  let vault: VaultStore

  func write(
    path: String, digest: String, root expectedRoot: URL? = nil, edit: (String) -> String?
  ) async -> Result<EditableRevision, EditAcknowledgement> {
    guard let root = await vault.openRoot(), expectedRoot == nil || expectedRoot == root else {
      return .failure(failed(.accessLost))
    }
    let read = await vault.read(relativePath: path, root: root)
    guard case .success((let data, let current)) = read,
      let source = String(data: data, encoding: .utf8)
    else { return .failure(failed(SaveFailureReason(read))) }
    guard current == digest else {
      return .failure(conflict(path: path, text: source, digest: current))
    }
    guard let edited = edit(source) else { return .failure(failed(nil)) }
    if edited == source {
      return .success(EditableRevision(relativePath: path, text: source, digest: digest))
    }
    let result = await vault.commit(
      relativePath: path, contents: Data(edited.utf8), expectedSHA256: digest, root: root)
    switch result {
    case .success(let confirmation):
      return .success(
        EditableRevision(relativePath: path, text: edited, digest: confirmation.sha256))
    case .failure(.conflict):
      let latest = await vault.read(relativePath: path, root: root)
      guard case .success((let bytes, let sha)) = latest else { return .failure(failed(nil)) }
      return .failure(
        conflict(path: path, text: String(decoding: bytes, as: UTF8.self), digest: sha))
    default:
      return .failure(failed(SaveFailureReason(result)))
    }
  }

  private func conflict(path: String, text: String, digest: String) -> EditAcknowledgement {
    .conflict(
      EditHold(
        commandID: UUID(), relativePath: path, candidateText: "", currentText: text,
        currentDigest: digest, message: EditCopy.conflict))
  }

  private func failed(_ reason: SaveFailureReason?) -> EditAcknowledgement {
    .failed(EditNotice(commandID: nil, message: reason?.message ?? EditCopy.notSaved, digest: nil))
  }
}
