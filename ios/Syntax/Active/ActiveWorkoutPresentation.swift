import SwiftUI

/// Whether the workout cover is up, and which session it shows. The app shell
/// owns this so a minimized workout stays reachable from every tab.
@MainActor @Observable final class ActiveWorkoutPresentation {
  var isPresented = false
  /// Replaces the launch session once a workout has been finished or discarded.
  var replacement: ActiveWorkoutModel?

  func resumeOpenWorkout(model: ActiveWorkoutModel, vault: VaultStore) async {
    guard replacement == nil, !model.hasWorkout else { return }
    if let snapshot = try? model.restore.load(), snapshot.stage != nil {
      guard let root = await vault.openRoot(), await vault.isOpenWritable(),
        await vault.isOpen(root: root), !Task.isCancelled, replacement == nil, !isPresented,
        (try? model.restore.load()) == snapshot, model.resumeStage(snapshot, root: root)
      else { return }
      model.liveWorkout.activate()
      return
    }
    let path = await model.restore.resumablePath(vault: vault) {
      await self.reconcileLiveActivity(model: model)
    }
    guard let path, !Task.isCancelled, replacement == nil, !model.hasWorkout, !isPresented
    else { return }
    await model.load(relativePath: path)
    model.liveWorkout.activate()
  }

  func reconcileLiveActivity(model: ActiveWorkoutModel) async {
    let current = current(fallback: model)
    let activeID =
      current.stagedWorkout != nil && current.setTimer.timer.set == nil
      ? nil : current.session?.activityID ?? (try? current.restore.load())?.activityID
    await RestLiveActivityManager.shared.endAll(keeping: activeID)
  }

  func current(fallback: ActiveWorkoutModel) -> ActiveWorkoutModel {
    replacement ?? fallback
  }
}

struct WorkoutExitButton: View {
  var close: (() -> Void)?
  var canExit: () -> Bool = { true }
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    Button {
      guard canExit() else { return }
      if let close { close() } else { dismiss() }
    } label: {
      Image(systemName: close == nil ? "chevron.down" : "xmark")
        .font(.body.weight(.semibold))
    }
    .accessibilityLabel(close == nil ? "Minimize workout" : "Close")
    .accessibilityIdentifier(close == nil ? "active-minimize" : "active-close")
  }
}
