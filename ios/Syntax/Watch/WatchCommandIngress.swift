import Foundation

extension WatchCommandHandler {
  /// Decodes one command or a batch envelope and returns the matching JSON ack.
  func handleJSON(_ data: Data) async -> Data {
    if let batch = try? WatchProtocolCodec.decode(WatchCommandBatch.self, from: data),
      !batch.commands.isEmpty || dataContainsCommandsKey(data)
    {
      let result = await handle(batch)
      return (try? WatchProtocolCodec.encode(result)) ?? Data()
    }
    if let command = try? WatchProtocolCodec.decode(WatchWorkoutCommand.self, from: data) {
      let ack = await handle(command)
      return (try? WatchProtocolCodec.encode(ack)) ?? Data()
    }
    let ack = WatchCommandAck.rejected(
      commandId: "", reason: .malformed, snapshot: currentSnapshot())
    return (try? WatchProtocolCodec.encode(ack)) ?? Data()
  }

  private func dataContainsCommandsKey(_ data: Data) -> Bool {
    guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
      return false
    }
    return object["commands"] != nil
  }
}
