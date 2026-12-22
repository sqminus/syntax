import SwiftUI

struct WatchFinishView: View {
  @ObservedObject var model: WatchSessionModel

  var body: some View {
    VStack(spacing: 10) {
      Spacer(minLength: 0)
      Button {
        model.finishWorkout()
      } label: {
        VStack(spacing: 8) {
          Image(systemName: "flag.checkered")
            .font(.title2.weight(.semibold))
          Text("Finish")
            .font(.headline)
        }
        .foregroundStyle(WatchInk.ink)
        .frame(maxWidth: .infinity)
      }
      .buttonStyle(.plain)
      .accessibilityLabel("Finish workout")
      Spacer(minLength: 0)
    }
    .padding(.horizontal, 8)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .contentShape(Rectangle())
  }
}
