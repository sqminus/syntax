import Foundation
import SwiftUI

enum EmptyVaultLaunch {
  /// The system folder picker cannot be scripted. When this is set, Choose a
  /// vault opens the internal container instead.
  static var isEnabled: Bool {
    #if DEBUG
      return ProcessInfo.processInfo.environment["SYNTAX_EMPTY_VAULT"] == "1"
    #else
      return false
    #endif
  }
}

extension VaultAccessStore {
  func openPreparedInternalVault() async {
    let workouts = VaultStore.defaultInternalVaultURL().appending(
      path: "workouts", directoryHint: .isDirectory)
    try? FileManager.default.createDirectory(at: workouts, withIntermediateDirectories: true)
    clearWorkoutFiles(in: workouts)
    // A remembered weight from an earlier run would replace the defaults this empty start expects.
    RememberedDefaultsStore.live.clearAll()
    selectionGeneration += 1
    let generation = selectionGeneration
    await store.noteUserSelection()
    let outcome = await store.openInternal()
    guard generation == selectionGeneration else { return }
    await applyOpen(outcome, generation: generation)
  }

  private func clearWorkoutFiles(in workouts: URL) {
    for file in SavedWorkoutFile.workoutFiles(in: workouts) {
      try? FileManager.default.removeItem(at: file)
    }
  }
}

enum SavedWorkoutFile {
  static func latest() -> String {
    let workouts = VaultStore.defaultInternalVaultURL().appending(
      path: "workouts", directoryHint: .isDirectory)
    let newest = workoutFiles(in: workouts).sorted {
      $0.lastPathComponent > $1.lastPathComponent
    }
    guard let file = newest.first else { return "" }
    return (try? String(contentsOf: file, encoding: .utf8)) ?? ""
  }

  static func workoutFiles(in workouts: URL) -> [URL] {
    let files = try? FileManager.default.contentsOfDirectory(
      at: workouts, includingPropertiesForKeys: nil)
    return (files ?? []).filter { VaultTrash.isListedWorkout($0.lastPathComponent) }
  }
}

/// The test process cannot open the app container, so this launch reads the
/// saved file and exposes that text.
struct SavedWorkoutProbe: View {
  @State private var text = ""

  var body: some View {
    Color.clear
      .frame(width: 1, height: 1)
      .accessibilityElement(children: .ignore)
      .accessibilityIdentifier("saved-workout-text")
      .accessibilityLabel(text.isEmpty ? "Saved workout" : text)
      .accessibilityValue(text)
      .task { text = await load() }
  }

  private func load() async -> String {
    for _ in 0..<20 {
      let latest = SavedWorkoutFile.latest()
      if latest.contains("status: finished") { return latest }
      try? await Task.sleep(for: .milliseconds(250))
    }
    return SavedWorkoutFile.latest()
  }
}
