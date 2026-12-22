import SwiftUI

struct HistoryListView: View {
  let vaultURL: URL?
  let accessMessage: String?
  let chooseVault: () -> Void
  var createVaultOnDevice: () -> Void = {}
  var repeatWorkout: ((RepeatLastPlan) -> Void)?
  var startScheduled: ((ScheduledSession) -> Void)?
  var routineSaved: () -> Void = {}
  var makeEditor: (@MainActor () -> ActiveWorkoutModel)?
  var openSettings: () -> Void = {}
  var requestedTab: Binding<HistorySectionTab?> = .constant(nil)
  let model: HistoryScreenModel

  @PaletteScheme private var colorScheme
  @Environment(\.workoutVault) private var vault
  @State private var tab = SnapshotLaunch.historyTab
  @State private var query = ""
  @State private var prQuery = ""
  @State private var customExercises: [CatalogExercise] = []

  var body: some View {
    viewport
      .navigationDestination(for: HistoryWorkoutRoute.self) { route in
        withWorkoutActions {
          if route.session == model.index.sessionID {
            if let detail = model.detail(id: route.fileName) {
              HistoryDetailView(detail: detail)
            } else if model.index.cloudPendingFiles.contains(route.fileName), let vault,
              let vaultURL
            {
              HistoryCloudWorkoutView(
                root: vaultURL, route: route, index: model.index, vault: vault)
            }
          }
        }
      }
      .navigationDestination(for: HistoryCalendarRoute.self) { route in
        withWorkoutActions {
          if route.session == model.index.sessionID {
            HistoryStatsDayList(
              fileNames: route.fileNames, title: route.title, session: route.session)
          }
        }
      }
      .navigationDestination(for: HistoryPlanDayRoute.self) { route in
        withWorkoutActions {
          if route.session == model.index.sessionID { HistoryPlanDayView(route: route) }
        }
      }
      .navigationDestination(for: ExerciseProgressionRoute.self) { route in
        withWorkoutActions {
          if route.session == model.index.sessionID {
            ExerciseProgressionView(
              name: route.name, points: progressionPoints(route.name), session: route.session)
          }
        }
      }
      .modifier(
        SnapshotHistoryOpener(screen: .exerciseProgression, item: mostLoggedExercise) { name in
          withWorkoutActions {
            ExerciseProgressionView(
              name: name, points: progressionPoints(name), session: model.index.sessionID)
          }
        }
      )
      .modifier(
        SnapshotHistoryOpener(screen: .historyDetail, item: snapshotWorkout) { fileName in
          withWorkoutActions {
            if let detail = model.detail(id: fileName) { HistoryDetailView(detail: detail) }
          }
        }
      )
      .environment(\.historyDelete, deleteAction)
      .environment(\.historyWorkoutActions, workoutActions)
  }

  private var viewport: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 20) {
        phaseContent
        if model.index.cloudPendingCount > 0 {
          HistoryCloudWorkouts(
            fileNames: model.index.cloudPendingFiles, session: model.index.sessionID)
        }
      }
      .tabContentColumn()
      .padding(.top, 8)
      .padding(.bottom, 24)
    }
    .refreshable {
      await model.load(vaultURL: vaultURL)
      if let vault { await CalendarPublisher.shared.refresh(vault) }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    .syntaxScreenBackground(colorScheme)
    .modifier(
      TabRootHeader(
        title: HistoryCopy.screenTitle,
        search: activeSearch
      ) {
        SettingsToolbarButton(id: "history-settings", action: openSettings)
      }
    )
    .task {
      if HistoryLaunch.opensFixtureHistory { await model.load(vaultURL: vaultURL) }
    }
    .task(id: vaultURL?.path) {
      customExercises = await CustomExerciseStore.load(from: vault)
    }
    .onChange(of: requestedTab.wrappedValue, initial: true) { _, next in
      guard let next else { return }
      tab = next
      requestedTab.wrappedValue = nil
    }
  }

  private var snapshotWorkout: String? {
    guard SnapshotLaunch.screen == .historyDetail else { return nil }
    return model.snapshot?.ordered.first?.fileName
  }

  private var mostLoggedExercise: String? {
    guard SnapshotLaunch.screen == .exerciseProgression else { return nil }
    return model.snapshot?.records.map(\.name)
      .max { progressionPoints($0).count < progressionPoints($1).count }
  }

  private func progressionPoints(_ name: String) -> [ExerciseProgressionPoint] {
    model.progressionPoints(name, customExercises: customExercises)
  }

  // Navigation destinations do not inherit the source list's environment.
  private func withWorkoutActions<Content: View>(@ViewBuilder content: () -> Content) -> some View {
    content()
      .environment(\.historyDelete, deleteAction)
      .environment(\.historyWorkoutActions, workoutActions)
      .environment(\.workoutVault, vault)
  }

  private var activeSearch: TabRootSearch? {
    guard hasWorkouts else { return nil }
    switch tab {
    case .workouts: return TabRootSearch(text: $query, prompt: HistoryListCopy.searchPrompt)
    case .records: return TabRootSearch(text: $prQuery, prompt: HistoryRecordsCopy.searchPrompt)
    }
  }

  private var workoutActions: HistoryWorkoutActions {
    model.workoutActions(
      vault: vault, repeatWorkout: repeatWorkout, startScheduled: startScheduled,
      routineSaved: routineSaved,
      makeEditor: makeEditor, customExercises: customExercises
    )
  }

  private var deleteAction: HistoryDeleteAction {
    HistoryDeleteAction { [model, vaultURL, vault] fileName in
      await model.delete(fileName: fileName, vaultURL: vaultURL, vault: vault)
    }
  }

  private var hasWorkouts: Bool {
    if case .ready(let rows) = displayedPhase { return !rows.isEmpty }
    return false
  }

  @ViewBuilder
  private var phaseContent: some View {
    switch displayedPhase {
    case .needsVault:
      needsVault
    case .loading:
      loading
    case .failed(let message):
      failure(message)
    case .ready(let rows):
      ready(rows)
        .modifier(SnapshotAppearMarker(screen: .history))
    }
  }

  private var displayedPhase: HistoryPhase {
    if vaultURL != nil, case .needsVault = model.phase {
      return .loading
    }
    return model.phase
  }

  private var needsVault: some View {
    VStack(alignment: .leading, spacing: 16) {
      if let accessMessage {
        failureText(accessMessage)
      }
      Button(TrainCopy.chooseVault, action: chooseVault)
        .buttonStyle(.syntaxPrimary(fullWidth: true))
        .accessibilityIdentifier("history-choose-vault")
      Button(TrainCopy.vaultOnDevice, action: createVaultOnDevice)
        .buttonStyle(.syntaxSecondary(fullWidth: true))
    }
  }

  private var loading: some View {
    VStack(alignment: .leading, spacing: 8) {
      ProgressView()
        .tint(DesignTokens.color(.ink2, scheme: colorScheme))
      Text(TrainCopy.reading)
        .font(DesignTokens.font(.body))
        .foregroundStyle(DesignTokens.color(.ink2, scheme: colorScheme))
    }
  }

  private func ready(_ rows: [HistoryRow]) -> some View {
    VStack(alignment: .leading, spacing: 16) {
      if rows.isEmpty {
        Text(HistoryCopy.empty)
          .font(DesignTokens.font(.body))
          .foregroundStyle(DesignTokens.color(.ink2, scheme: colorScheme))
          .fixedSize(horizontal: false, vertical: true)
      } else {
        HistoryTabStrip(selection: $tab)
        tabBody
      }
    }
  }

  @ViewBuilder
  private var tabBody: some View {
    if let snapshot = model.snapshot {
      switch tab {
      case .workouts:
        HistoryWorkoutList(snapshot: snapshot, session: model.index.sessionID, query: query)
      case .records:
        HistoryRecordsList(
          allRows: snapshot.records, session: model.index.sessionID, query: prQuery
        )
        .modifier(SnapshotAppearMarker(screen: .historyPRs))
      }
    }
  }

  private func failure(_ message: String) -> some View {
    VStack(alignment: .leading, spacing: 16) {
      failureText(message)
      Button(HistoryCopy.retry) {
        Task { await model.load(vaultURL: vaultURL) }
      }
      .buttonStyle(.syntaxSecondary)
      .accessibilityIdentifier("history-retry")
    }
  }

  private func failureText(_ message: String) -> some View {
    Text(message)
      .font(DesignTokens.font(.body))
      .foregroundStyle(DesignTokens.color(.red, scheme: colorScheme))
      .fixedSize(horizontal: false, vertical: true)
      .accessibilityAddTraits(.updatesFrequently)
  }
}
