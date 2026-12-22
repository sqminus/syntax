import SwiftUI
import UIKit
import UniformTypeIdentifiers

@main
struct SyntaxApp: App {
  @AppStorage(AppSettingsKey.theme) private var theme = AppTheme.system

  init() {
    AppPalette.migrateStoredChoice()
    SnapshotLaunch.prepare()
    WorkoutNotificationDelegate.shared.register()
    WatchConnectivityPhoneSession.shared.activate()
  }

  var body: some Scene {
    WindowGroup {
      AppTabs()
        .modifier(RootColorSchemeMarker())
        .preferredColorScheme(ScreenshotScheme.preferred ?? theme.colorScheme)
    }
  }
}

private enum AppTab: String, CaseIterable, Identifiable {
  case exercises = "Exercises"
  case train = "Train"
  case history = "History"

  var id: String { rawValue }

  /// Outline when idle, filled only while selected.
  func symbol(selected: Bool) -> String {
    let base =
      switch self {
      case .exercises: "dumbbell"
      case .train: "bolt"
      case .history: "clock"
      }
    return selected ? "\(base).fill" : base
  }
}

/// One vault and one commit coordinator for the whole app.
@MainActor
private final class AppServices {
  let vault = VaultStore()
  let editor = SDKWorkoutTextEditor()
  let coordinator: SetCommitCoordinator
  let workoutIndex = VaultWorkoutIndex(diskCache: .live)
  lazy var history = HistoryScreenModel(index: workoutIndex)

  init() {
    coordinator = SetCommitCoordinator(
      vault: vault,
      journal: FileRecoveryJournal(root: FileRecoveryJournal.defaultRoot()),
      editor: editor
    )
  }

  func makeActive() -> ActiveWorkoutModel {
    ActiveWorkoutModel(coordinator: coordinator, documents: editor)
  }

  func makeSavedWorkoutEditor() -> ActiveWorkoutModel {
    ActiveWorkoutModel(coordinator: coordinator, documents: editor, mode: .savedWorkout)
  }
}

private struct AppTabs: View {
  @Environment(\.scenePhase) private var scenePhase
  @PaletteScheme private var colorScheme
  @State private var selection: AppTab = AppTabs.initialTab()
  @StateObject private var vaultAccess: VaultAccessStore
  @StateObject private var edits: WorkoutEditStore
  @StateObject private var active: ActiveWorkoutModel
  @State private var finishModel: WorkoutFinishModel
  @State private var services: AppServices
  @State private var presentation = ActiveWorkoutPresentation()
  @State private var isChoosingVault = false
  @State private var showsSettings = SnapshotLaunch.opensSettings
  @State private var choosesVaultOnDismiss = false
  @State private var startRequest: TrainStartChoice?
  @State private var requestedHistoryTab: HistorySectionTab?
  @State private var needsForegroundRefresh = false
  @State private var requestedWorkoutID: UUID?
  @State private var garminWatch = GarminWatchSession()

  /// Keep the opened vault alive when SwiftUI rebuilds the tab view.
  init() {
    let services = AppServices()
    _services = State(initialValue: services)
    _finishModel = State(
      initialValue: WorkoutFinishModel(vault: services.vault, workoutIndex: services.workoutIndex))
    _vaultAccess = StateObject(
      wrappedValue: VaultAccessStore(
        store: services.vault, opensDefaultVault: DefaultVaultFolder.opensOnFreshLaunch,
        workoutIndex: services.workoutIndex))
    _edits = StateObject(wrappedValue: WorkoutEditStore(coordinator: services.coordinator))
    _active = StateObject(wrappedValue: services.makeActive())
  }

  private func chooseVault() {
    if EmptyVaultLaunch.isEnabled {
      Task { await vaultAccess.openPreparedInternalVault() }
      return
    }
    isChoosingVault = true
  }

  private static func initialTab() -> AppTab {
    if HistoryLaunch.opensFixtureHistory {
      return .history
    }
    #if DEBUG
      let arguments = ProcessInfo.processInfo.arguments
      let index = arguments.firstIndex(of: "-SYNTAX_TAB").map { $0 + 1 }
      let requested =
        SnapshotLaunch.tabName ?? index.flatMap { $0 < arguments.count ? arguments[$0] : nil }
      if let tab = AppTab.allCases.first(where: { $0.rawValue.lowercased() == requested }) {
        return tab
      }
    #endif
    return .train
  }

  private func miniBarHost(_ placement: ActiveMiniBarHost.Placement) -> ActiveMiniBarHost {
    ActiveMiniBarHost(
      placement: placement, model: presentation.current(fallback: active),
      finishModel: finishModel, presentation: presentation, resume: resumeWorkout)
  }

  /// The cover hangs off Train, so Train must be on screen before it can present.
  private func resumeWorkout() {
    guard selection != .train else {
      presentation.isPresented = true
      return
    }
    selection = .train
    Task { @MainActor in
      await Task.yield()
      presentation.isPresented = true
    }
  }

  private func resumeFromNotification() {
    let delegate = WorkoutNotificationDelegate.shared
    guard delegate.requestsResume else { return }
    let current = presentation.current(fallback: active)
    let canResume = current.relativePath != nil || current.setTimer.timer.set != nil
    if canResume && !current.isClosing && finishModel.summary == nil {
      delegate.requestsResume = false
      resumeWorkout()
    } else if current.hasWorkout || (try? current.restore.load()) == nil {
      delegate.requestsResume = false
    }
  }

  /// Train's start flow and its prompts hang off Train, so Train must be on screen first.
  private func repeatWorkout(_ plan: RepeatLastPlan) {
    requestTrainStart(.repeatLast(plan))
  }

  private func requestTrainStart(_ choice: TrainStartChoice) {
    guard selection != .train else {
      startRequest = choice
      return
    }
    selection = .train
    Task { @MainActor in
      await Task.yield()
      startRequest = choice
    }
  }

  private func chooseVaultIfAsked() {
    guard choosesVaultOnDismiss else { return }
    choosesVaultOnDismiss = false
    chooseVault()
  }

  private func openSettings() {
    showsSettings = true
  }

  private var historyActions: HistoryWorkoutActions {
    services.history.workoutActions(
      vault: services.vault, repeatWorkout: repeatWorkout,
      routineSaved: { Task { await vaultAccess.refreshSummary() } },
      makeEditor: services.makeSavedWorkoutEditor)
  }

  private var historyDelete: HistoryDeleteAction {
    HistoryDeleteAction { name in
      await services.history.delete(
        fileName: name, vaultURL: vaultAccess.selectedVaultURL, vault: services.vault)
    }
  }

  @ViewBuilder
  private func tabRoot(_ tab: AppTab) -> some View {
    switch tab {
    case .exercises:
      LibraryView(
        vaultURL: vaultAccess.selectedVaultURL,
        accessMessage: vaultAccess.accessMessage,
        openSettings: openSettings, workoutIndex: services.workoutIndex
      )
      .environment(\.workoutVault, services.vault)
    case .train:
      trainView
    case .history:
      HistoryListView(
        vaultURL: vaultAccess.selectedVaultURL,
        accessMessage: vaultAccess.accessMessage,
        chooseVault: { isChoosingVault = true },
        createVaultOnDevice: { vaultAccess.createVaultOnDevice() },
        repeatWorkout: repeatWorkout,
        startScheduled: { requestTrainStart(.scheduled($0)) },
        routineSaved: { Task { await vaultAccess.refreshSummary() } },
        makeEditor: services.makeSavedWorkoutEditor,
        openSettings: openSettings,
        requestedTab: $requestedHistoryTab,
        model: services.history
      )
      .environment(\.workoutVault, services.vault)
    }
  }

  private var trainView: some View {
    TrainView(
      vaultURL: vaultAccess.selectedVaultURL,
      accessMessage: vaultAccess.accessMessage,
      inspectionState: vaultAccess.inspectionState,
      chooseVault: { chooseVault() },
      createVaultOnDevice: { vaultAccess.createVaultOnDevice() },
      editAcknowledgement: edits.acknowledgement,
      reloadEdit: { Task { await edits.reload() } },
      retryEdit: {
        Task {
          await edits.retry()
          await presentation.resumeOpenWorkout(model: active, vault: services.vault)
        }
      },
      discardEdit: { Task { await edits.finishReview() } },
      active: active,
      presentation: presentation,
      activePreviewPath: vaultAccess.activePreviewPath,
      finishModel: finishModel,
      makeActive: services.makeActive,
      refreshSummary: { await vaultAccess.refreshSummary() },
      openSettings: openSettings,
      openHistoryStats: {
        requestedHistoryTab = .workouts
        selection = .history
      },
      startRequest: $startRequest, workoutIndex: services.workoutIndex
    )
    .environment(\.workoutVault, services.vault)
  }
}

extension AppTabs {
  var body: some View {
    TabView(selection: $selection) {
      ForEach(AppTab.allCases) { tab in
        NavigationStack { tabRoot(tab) }
          .modifier(miniBarHost(.tabContent))
          .background { BottomTabBarEnforcer() }
          .tabItem {
            Label(LocalizedStringKey(tab.rawValue), systemImage: tab.symbol(selected: selection == tab))
              .environment(\.symbolVariants, .none)
          }
          .tag(tab)
      }
    }
    .environment(\.historyWorkoutActions, historyActions)
    .environment(\.historyDelete, historyDelete)
    .modifier(miniBarHost(.tabView))
    .onAppear {
      VaultWorkoutIndex.appIndex = services.workoutIndex
      WatchConnectivityPhoneSession.shared.bind(
        currentWorkout: { presentation.current(fallback: active) }, finisher: finishModel)
      garminWatch.attach(workout: active, finishModel: finishModel)
    }
    .onOpenURL { url in
      if url.scheme == "syntax-fitness-ciq" {
        ConnectIQGarminWatchTransport.shared.handle(url)
        return
      }
      if let token = CalendarBinding.token(for: url) {
        Task {
          await vaultAccess.awaitCurrentAccess()
          guard let root = vaultAccess.selectedVaultURL,
            let session = try? await CalendarPublisher.shared.resolve(
              token, vault: services.vault, root: root),
            vaultAccess.selectedVaultURL == root, finishModel.summary == nil, startRequest == nil
          else { return }
          let current = presentation.current(fallback: active)
          guard !current.hasWorkout, current.setTimer.timer.set == nil,
            (try? current.restore.load()) == nil
          else { return }
          showsSettings = false
          requestTrainStart(.calendar(session, root))
        }
        return
      }
      guard url.scheme == "syntax-workout", url.host == "session",
        let id = UUID(uuidString: url.lastPathComponent)
      else { return }
      let current = presentation.current(fallback: active)
      if current.session?.activityID == id {
        resumeWorkout()
      } else if current.session == nil, (try? current.restore.load())?.activityID == id {
        requestedWorkoutID = id
        selection = .train
      }
    }
    .onChange(of: active.session?.activityID) { _, id in
      garminWatch.workoutDidChange()
      WatchConnectivityPhoneSession.shared.publishCurrentSnapshot()
      guard let id, requestedWorkoutID == id else { return }
      requestedWorkoutID = nil
      resumeWorkout()
    }
    .onChange(of: presentation.replacement?.session?.activityID) { _, _ in
      WatchConnectivityPhoneSession.shared.publishCurrentSnapshot()
    }
    .onChange(of: WorkoutNotificationDelegate.shared.requestsResume, initial: true) { _, _ in
      resumeFromNotification()
    }
    .onChange(of: presentation.isPresented, initial: true) { _, isPresented in
      WorkoutNotificationDelegate.shared.workoutIsPresented = isPresented
    }
    .task(id: scenePhase) {
      guard scenePhase == .active else { return }
      await presentation.reconcileLiveActivity(model: active)
      await CalendarPublisher.shared.refresh(services.vault)
    }
    .onChange(of: scenePhase) { _, phase in
      if phase == .background { needsForegroundRefresh = true }
      if phase == .active, needsForegroundRefresh {
        needsForegroundRefresh = false
        Task { await services.workoutIndex.refresh() }
      }
    }
    .task(id: vaultAccess.selectedVaultURL) {
      if vaultAccess.selectedVaultURL != nil {
        await edits.recover()
        await CalendarPublisher.shared.refresh(services.vault)
        await presentation.resumeOpenWorkout(model: active, vault: services.vault)
      }
      await presentation.reconcileLiveActivity(model: active)
      resumeFromNotification()
    }
    .tint(DesignTokens.color(.accent, scheme: colorScheme))
    .modifier(BottomTabBar())
    // The folder picker cannot open over the sheet, so it waits for the dismissal.
    .sheet(isPresented: $showsSettings, onDismiss: chooseVaultIfAsked) {
      settings
    }
    .fileImporter(
      isPresented: $isChoosingVault,
      allowedContentTypes: [.folder],
      allowsMultipleSelection: false
    ) { result in
      vaultAccess.select(result)
    }
  }

  private var settings: some View {
    NavigationStack {
      SettingsScreen(
        vaultURL: vaultAccess.selectedVaultURL,
        inspectionState: vaultAccess.inspectionState,
        chooseVault: {
          choosesVaultOnDismiss = true
          showsSettings = false
        },
        done: { showsSettings = false }
      )
    }
    .environment(\.workoutVault, services.vault)
    .modifier(SnapshotAppearMarker(screen: .settings))
  }
}
