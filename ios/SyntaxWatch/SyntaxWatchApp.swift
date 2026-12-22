import SwiftUI

@main
struct SyntaxWatchApp: App {
  @StateObject private var model = WatchSessionModel.live()

  var body: some Scene {
    WindowGroup {
      WatchWorkoutView(model: model)
        .onAppear { model.start() }
    }
  }
}
