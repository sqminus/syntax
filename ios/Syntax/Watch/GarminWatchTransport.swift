import Foundation

enum GarminWatchTransportError: Error, Equatable {
  case unavailable
}

@MainActor
protocol GarminWatchTransport: AnyObject {
  var isAvailable: Bool { get }
  func send(_ payload: Data) async throws
  func setReceiver(_ handler: (@MainActor (Data) -> Void)?)
}

enum GarminWatchPayload {
  static func jsonData(from message: Any) -> Data? {
    if let data = message as? Data { return data }
    if let text = message as? String { return Data(text.utf8) }
    if JSONSerialization.isValidJSONObject(message) {
      return try? JSONSerialization.data(withJSONObject: message)
    }
    return nil
  }
}
