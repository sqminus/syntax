import SwiftUI

/// Up Next on Train: `next.md` when present, otherwise the next planned `schedule.md` day.
struct TrainUpNextSection: View {
  let store: UpNextStore
  let vaultURL: URL?
  let start: (TrainStartChoice) -> Void
  let failed: (String) -> Void
  let routineSaved: (String) -> Void

  @Environment(\.workoutVault) private var workoutVault

  var body: some View {
    if let loaded = store.loaded {
      UpNextCard(
        file: loaded.file, start: { start(.upNext(loaded)) }, clear: clear,
        onRoutineSaved: routineSaved)
    } else if let scheduled = store.scheduled {
      UpNextCard(
        file: scheduled.file, goalTitle: scheduled.goalTitle,
        start: { start(.scheduled(scheduled)) }, clear: nil, onRoutineSaved: routineSaved)
    }
  }

  private func clear() {
    Task {
      let cleared = await store.clear(vault: workoutVault, root: vaultURL)
      if !cleared, let error = store.lastClearError { failed(error) }
    }
  }
}
