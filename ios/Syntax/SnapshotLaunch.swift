import Foundation
import SwiftUI
import UIKit

/// Debug launch arguments that open a prepared vault on one screen. Release builds ignore them.
enum SnapshotLaunch {
  /// Each case is also listed in `scripts/snapshot_lib/scenarios.py`; add a case only with the
  /// code that opens and marks the screen, or the shot silently repeats the tab root.
  enum Screen: String {
    case train
    case history
    case historyPRs = "history-prs"
    case historyDetail = "history-detail"
    case historyEdit = "history-edit"
    case exerciseProgression = "exercise-progression"
    case exercises
    case settings
    case active
    case activeLogged = "active-logged"
    case activeSetTimer = "active-set-timer"
    case activeRestKeypad = "active-rest-keypad"
    case addExercise = "add-exercise"
    case summary
    case plateCalculator = "plate-calculator"
    case shareCard = "share-card"
  }

  static var screen: Screen? {
    #if DEBUG
      value(after: "-SYNTAX_SCREEN").flatMap(Screen.init)
    #else
      nil
    #endif
  }

  #if DEBUG && targetEnvironment(simulator)
    /// A UI test can reopen its own sandbox after a language relaunch. Accept
    /// only a UUID, never an external folder or a path to an existing vault.
    static let simulatorRunRoot: URL? = {
      guard let token = ProcessInfo.processInfo.environment["SYNTAX_SIMULATOR_RUN"],
        let id = UUID(uuidString: token)
      else { return nil }
      return FileManager.default.temporaryDirectory
        .appending(path: "SyntaxUITests", directoryHint: .isDirectory)
        .appending(path: id.uuidString, directoryHint: .isDirectory)
    }()
  #endif

  static var fixtureVault: URL? {
    #if DEBUG
      value(after: "-SYNTAX_FIXTURE_VAULT").map { URL(filePath: $0, directoryHint: .isDirectory) }
    #else
      nil
    #endif
  }

  /// The lowercased tab name the screen lives on.
  static var tabName: String? {
    switch screen {
    case .history, .historyPRs, .historyDetail, .historyEdit,
      .exerciseProgression:
      "history"
    case .exercises: "exercises"
    case .none: nil
    default: "train"
    }
  }

  /// The History sub-tab the screen opens on.
  static var historyTab: HistorySectionTab {
    switch screen {
    case .historyPRs, .exerciseProgression: .records
    default: .workouts
    }
  }

  /// Settings is presented at launch for its own shot and for sheets it opens.
  static var opensSettings: Bool { screen == .settings }

  /// Applies the palette and drops any workout a previous launch left open.
  static func prepare(_ defaults: UserDefaults = .standard) {
    #if DEBUG
      guard fixtureVault != nil else { return }
      try? SessionRestore(root: SessionRestore.defaultRoot()).clear()
      let palettes: [String: AppPalette] = [
        "mono": .monochrome, "paper": .warmPaper, "contrast": .contrast, "slate": .slate,
      ]
      if let name = value(after: "-SYNTAX_PALETTE"), let palette = palettes[name] {
        defaults.set(palette.rawValue, forKey: AppSettingsKey.palette)
      }
    #endif
  }

  #if DEBUG
    /// Lets the screen settle, then tells the capture script it may shoot.
    static func markReady() async {
      guard let vault = fixtureVault else { return }
      guard await presentationSettled() else { return }
      // A cancelled wait means the screen went away mid-settle; shooting now would miss it.
      guard (try? await Task.sleep(for: .milliseconds(settleMilliseconds))) != nil else { return }
      let marker = vault.deletingLastPathComponent().appending(path: "snapshot-ready")
      try? Data((screen?.rawValue ?? "").utf8).write(to: marker)
    }

    /// SwiftUI starts a sheet's content tasks before UIKit finishes presenting it, so wait
    /// until the presented controller chain is deep enough and no longer transitioning.
    @MainActor
    private static func presentationSettled() async -> Bool {
      while !Task.isCancelled {
        if let top = topPresented(depth: presentationDepth), !top.isBeingPresented {
          return true
        }
        try? await Task.sleep(for: .milliseconds(50))
      }
      return false
    }

    @MainActor
    private static func topPresented(depth: Int) -> UIViewController? {
      let windows = UIApplication.shared.connectedScenes
        .compactMap { $0 as? UIWindowScene }
        .flatMap(\.windows)
      guard var top = windows.first(where: \.isKeyWindow)?.rootViewController else { return nil }
      for _ in 0..<depth {
        guard let next = top.presentedViewController else { return nil }
        top = next
      }
      return top
    }

    private static var presentationDepth: Int {
      switch screen {
      case .addExercise, .plateCalculator, .shareCard: 2
      case .settings, .active, .activeLogged, .activeSetTimer, .activeRestKeypad, .summary,
        .historyEdit:
        1
      default: 0
      }
    }

    /// Presented screens need their slide-in animation to finish; tab roots only a layout pass.
    private static var settleMilliseconds: Int {
      switch screen {
      case .none, .train, .history, .exercises:
        150
      default: 650
      }
    }

    private static func value(after flag: String) -> String? {
      let arguments = ProcessInfo.processInfo.arguments
      guard let index = arguments.firstIndex(of: flag), index + 1 < arguments.count else {
        return nil
      }
      let value = arguments[index + 1]
      return value.isEmpty || value.hasPrefix("-") ? nil : value
    }
  #endif
}

/// Starts the first routine, or finishes the newest workout, once the vault is ready.
struct SnapshotTrainLink: ViewModifier {
  let inspection: VaultInspectionState
  let vaultURL: URL?
  let active: ActiveWorkoutModel?
  let finishModel: WorkoutFinishModel?
  let presentation: ActiveWorkoutPresentation

  @Environment(\.workoutVault) private var vault
  @State private var didRun = false

  func body(content: Content) -> some View {
    #if DEBUG
      content.task(id: inspection) { await run() }
    #else
      content
    #endif
  }

  #if DEBUG
    private func run() async {
      guard !didRun, case .ready(let summary) = inspection, let vault, let active else { return }
      switch SnapshotLaunch.screen {
      case .active, .activeRestKeypad, .activeSetTimer, .addExercise, .plateCalculator:
        guard let choice = SnapshotActiveEntry.startChoice(routineName: summary.routineNames.first)
        else { return }
        didRun = true
        let result = await TrainStart(vault: vault).begin(choice) { active }
        if result == .started {
          if SnapshotLaunch.screen == .activeRestKeypad {
            active.session?.startRest(
              at: .now, duration: 75, exerciseIndex: active.draft.exerciseIndex)
          }
          presentation.isPresented = true
        }
      case .activeLogged:
        guard let path = newestWorkoutPath() else { return }
        didRun = true
        await active.load(relativePath: path)
        presentation.isPresented = true
      case .summary, .shareCard:
        guard let path = newestWorkoutPath() else { return }
        didRun = true
        await active.load(relativePath: path)
        await active.finish(using: finishModel)
        presentation.isPresented = true
      default:
        return
      }
    }

    private func newestWorkoutPath() -> String? {
      guard let vaultURL else { return nil }
      let folder = vaultURL.appending(path: "workouts", directoryHint: .isDirectory)
      let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
      let newest = names.filter(VaultTrash.isListedWorkout).max()
      return newest.map { "workouts/\($0)" }
    }
  #endif
}

/// Train fills in from loads that finish after the vault scan, so it is ready only once they land.
struct SnapshotTrainReadiness: Equatable {
  let inspection: VaultInspectionState
  let historyLoaded: Bool
  let loadedRoutines: Set<String>

  var isReady: Bool {
    guard case .ready(let summary) = inspection, historyLoaded else { return false }
    return Set(summary.routineNames).isSubset(of: loadedRoutines)
  }
}

struct SnapshotTrainReadyMarker: ViewModifier {
  let readiness: SnapshotTrainReadiness

  func body(content: Content) -> some View {
    #if DEBUG
      content.task(id: readiness.isReady) {
        guard readiness.isReady, SnapshotLaunch.screen == .train else { return }
        await SnapshotLaunch.markReady()
      }
    #else
      content
    #endif
  }
}

/// Marks a presented screen ready from inside it, so the shot never precedes the presentation.
struct SnapshotAppearMarker: ViewModifier {
  let screen: SnapshotLaunch.Screen
  var ready = true

  func body(content: Content) -> some View {
    #if DEBUG
      content.task(id: ready) {
        guard ready, SnapshotLaunch.screen == screen else { return }
        await SnapshotLaunch.markReady()
      }
    #else
      content
    #endif
  }
}

/// Opens a sheet after its host has appeared; an initial `true` is dropped mid-presentation.
struct SnapshotSheetOpener: ViewModifier {
  let screen: SnapshotLaunch.Screen
  @Binding var isPresented: Bool

  func body(content: Content) -> some View {
    #if DEBUG
      content.task {
        guard SnapshotLaunch.screen == screen else { return }
        try? await Task.sleep(for: .milliseconds(500))
        isPresented = true
      }
    #else
      content
    #endif
  }
}

/// Scrolls the enclosing scroll view until this view's bottom edge shows, then marks the shot ready.
struct SnapshotScrollMarker: ViewModifier {
  let screen: SnapshotLaunch.Screen

  @ViewBuilder
  func body(content: Content) -> some View {
    #if DEBUG
      if SnapshotLaunch.screen == screen {
        ScrollViewReader { proxy in
          content
            .id(screen)
            .task {
              // The first layout pass has to place the target before the proxy can find it.
              try? await Task.sleep(for: .milliseconds(300))
              proxy.scrollTo(screen, anchor: .bottom)
              await SnapshotLaunch.markReady()
            }
        }
      } else {
        content
      }
    #else
      content
    #endif
  }
}

/// Opens the plate calculator on a 100 kg barbell load over the live workout.
struct SnapshotPlateCalculator: ViewModifier {
  @State private var isPresented = false

  func body(content: Content) -> some View {
    #if DEBUG
      content
        .modifier(SnapshotSheetOpener(screen: .plateCalculator, isPresented: $isPresented))
        .sheet(isPresented: $isPresented) {
          PlateCalculatorSheet(initialWeight: 100, unit: .kilograms)
            .modifier(SnapshotAppearMarker(screen: .plateCalculator))
        }
    #else
      content
    #endif
  }
}

struct SnapshotHistoryOpener<Destination: View>: ViewModifier {
  let screen: SnapshotLaunch.Screen
  let item: String?
  @ViewBuilder let destination: (String) -> Destination

  @State private var opened: String?

  @ViewBuilder
  func body(content: Content) -> some View {
    #if DEBUG
      if SnapshotLaunch.screen == screen {
        content
          .navigationDestination(item: $opened) { destination($0) }
          .task(id: item) {
            guard opened == nil, let item else { return }
            try? await Task.sleep(for: .milliseconds(500))
            opened = item
          }
      } else {
        content
      }
    #else
      content
    #endif
  }
}

/// Shows the rendered share card for the finished workout instead of the system share sheet,
/// which a screenshot cannot capture reliably.
struct SnapshotShareCardPreview: ViewModifier {
  let card: WorkoutShareCardContent
  @PaletteScheme private var colorScheme
  @State private var isPresented = false

  func body(content: Content) -> some View {
    #if DEBUG
      content
        .modifier(SnapshotSheetOpener(screen: .shareCard, isPresented: $isPresented))
        .sheet(isPresented: $isPresented) {
          ScrollView {
            WorkoutShareCardView(content: card, scheme: colorScheme)
              .clipShape(
                RoundedRectangle(cornerRadius: DesignTokens.radius(.card), style: .continuous)
              )
              .padding(DesignTokens.Spacing.lg)
              .frame(maxWidth: .infinity)
          }
          .syntaxScreenBackground(colorScheme)
          .accessibilityIdentifier("share-card-preview")
          .modifier(SnapshotAppearMarker(screen: .shareCard))
        }
    #else
      content
    #endif
  }
}
