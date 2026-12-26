import SwiftUI

struct HistoryCloudWorkouts: View {
  let fileNames: [String]
  let session: Int

  var body: some View {
    DisclosureGroup("\(fileNames.count) workouts pending download") {
      LazyVStack(alignment: .leading, spacing: DesignTokens.Spacing.sm) {
        ForEach(fileNames, id: \.self) { fileName in
          NavigationLink(
            HistoryWorkout.stem(fileName),
            value: HistoryWorkoutRoute(fileName: fileName, session: session))
        }
      }
    }
    .font(DesignTokens.font(.label))
  }
}

struct HistoryCloudWorkoutView: View {
  let root: URL
  let route: HistoryWorkoutRoute
  let index: VaultWorkoutIndex
  let vault: VaultStore

  @PaletteScheme private var colorScheme
  @State private var phase: Phase = .loading

  private enum Phase {
    case loading
    case ready(HistoryDetail)
    case unavailable
  }

  var body: some View {
    Group {
      switch phase {
      case .loading:
        ProgressView()
      case .ready(let detail):
        HistoryDetailView(detail: detail)
      case .unavailable:
        Text(HistoryCopy.unreadable)
          .font(DesignTokens.font(.body))
          .foregroundStyle(DesignTokens.color(.ink2, scheme: colorScheme))
      }
    }
    .task { await load() }
  }

  private func load() async {
    let fileName = route.fileName
    guard index.sessionID == route.session else { return }
    guard
      case .success((let data, _)) = await vault.read(relativePath: "workouts/\(fileName)", root: root)
    else {
      phase = .unavailable
      return
    }
    let workout = await Task.detached(priority: .userInitiated) {
      VaultHistoryReader.workout(named: fileName, data: data)
    }.value
    guard !Task.isCancelled, index.sessionID == route.session else { return }
    phase =
      workout.status == "in-progress" ? .unavailable : .ready(HistoryDetailModel.make(workout))
    await index.refresh()
  }
}
