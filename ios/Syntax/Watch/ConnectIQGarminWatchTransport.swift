import SwiftUI

@MainActor
final class ConnectIQGarminWatchTransport: ObservableObject, GarminWatchTransport {
  static let shared = ConnectIQGarminWatchTransport()

  private let link = SyntaxIQ()
  @Published private(set) var deviceName: String?
  @Published private(set) var choices: [String] = []
  @Published var choosing = false
  var onReady: (() -> Void)?
  var isAvailable: Bool { deviceName != nil }

  private init() {
    deviceName = link.deviceName
    link.onReady = { [weak self] in self?.onReady?() }
  }

  func chooseWatch() {
    link.chooseWatch()
  }

  func handle(_ url: URL) {
    choices = link.choices(url)
    choosing = !choices.isEmpty
  }

  func select(_ index: Int) {
    link.selectIndex(index)
    deviceName = link.deviceName
    onReady?()
  }

  func disconnect() {
    link.disconnect()
    deviceName = nil
  }

  func send(_ payload: Data) async throws {
    guard isAvailable, let message = String(data: payload, encoding: .utf8) else {
      throw GarminWatchTransportError.unavailable
    }
    let sent = await withCheckedContinuation { continuation in
      link.transmit(message) { continuation.resume(returning: $0) }
    }
    if !sent { throw GarminWatchTransportError.unavailable }
  }

  func setReceiver(_ handler: (@MainActor (Data) -> Void)?) {
    link.onMessage = { message in
      guard let data = GarminWatchPayload.jsonData(from: message) else { return }
      handler?(data)
    }
  }
}

struct GarminPairingRow: View {
  @ObservedObject private var transport = ConnectIQGarminWatchTransport.shared

  var body: some View {
    Group {
      if let name = transport.deviceName {
        Menu {
          Button("Change watch") { transport.chooseWatch() }
          Button("Disconnect", role: .destructive) { transport.disconnect() }
        } label: {
          LabeledContent("Garmin", value: name)
        }
      } else {
        Button("Connect Garmin watch") { transport.chooseWatch() }
      }
    }
    .accessibilityIdentifier("settings-garmin")
    .confirmationDialog("Sync workouts with this watch?", isPresented: $transport.choosing) {
      ForEach(transport.choices.indices, id: \.self) { index in
        Button(transport.choices[index]) { transport.select(index) }
      }
    }
  }
}
