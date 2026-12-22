import SwiftUI

struct TrainView: View {
  let vaultURL: URL?
  let accessMessage: String?
  let inspectionState: VaultInspectionState
  let chooseVault: () -> Void
  var createVaultOnDevice: () -> Void = {}
  var editAcknowledgement: EditAcknowledgement = .idle
  var reloadEdit: () -> Void = {}
  var retryEdit: () -> Void = {}
  var discardEdit: () -> Void = {}
  var active: ActiveWorkoutModel?
  @Bindable var presentation: ActiveWorkoutPresentation
  var activePreviewPath: String?
  var finishModel: WorkoutFinishModel?
  var makeActive: (() -> ActiveWorkoutModel)?
  var refreshSummary: () async -> Bool = { false }
  var openSettings: () -> Void = {}
  var openHistoryStats: () -> Void = {}
  var startRequest: Binding<TrainStartChoice?> = .constant(nil)
  let workoutIndex: VaultWorkoutIndex

  @PaletteScheme private var colorScheme
  @Environment(\.scenePhase) private var scenePhase
  @Environment(\.workoutVault) private var workoutVault
  @State private var prompt = InProgressPrompt()
  @State private var discardFailure: WorkoutDiscardFailure?
  @State private var discardingWorkout = false
  @State private var startingWorkout = false
  @State private var pendingStart: TrainStartChoice?
  @State private var historyRevision = 0
  @State private var routines = TrainRoutineStore()
  @State private var routineMessage: String?
  @State private var loadedRoutines: Set<String> = []
  @State private var upNext = UpNextStore()
  @State private var selectedWeekDay: WeeklyActivity.Day?
  private var history: ExerciseHistoryIndex { workoutIndex.exercises }
  var body: some View {
    viewport
      .modifier(discardAlert(inCover: false))
      .modifier(WorkoutStartAlert(message: $routineMessage, isVisible: !presentation.isPresented))
      .modifier(
        TrainDiscardDialogs(
          prompt: prompt, presentation: presentation, pendingStart: $pendingStart,
          hasLoggedSets: { (presentation.replacement ?? active)?.hasLoggedSets == true },
          discard: { await discardActiveWorkout(startNew: true, scope: $0) })
      )
      .modifier(
        TrainDayWorkoutsPresenter(
          day: $selectedWeekDay, workouts: workouts(forDayKey:),
          repeatWorkout: { requestStart(.repeatLast($0)) })
      )
      .environment(history)
      .onChange(of: history.generation, initial: true) { publishHistory() }
      .modifier(
        VaultSwitchGuard(
          vaultURL: vaultURL, session: presentation.replacement ?? active,
          clearStale: clearStaleSession)
      )
      .modifier(UpNextLoader(store: upNext, vaultURL: vaultURL, revision: historyRevision))
      .onChange(of: finishModel?.summary != nil) { _, saved in
        guard saved, let path = (presentation.replacement ?? active)?.relativePath else { return }
        Task {
          await upNext.workoutFinished(path: path, vault: workoutVault, root: vaultURL)
          await upNext.scheduledWorkoutFinished(path: path, vault: workoutVault)
        }
      }
  }

  private var viewport: some View {
    scrollContent
      .refreshable {
        await workoutIndex.refresh()
        await routines.reload(using: refreshSummary)
        await upNext.reload(vault: vaultURL == nil ? nil : workoutVault)
      }
      .task(id: scenePhase) {
        if scenePhase == .active { await routines.reload(using: refreshSummary) }
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
      .syntaxScreenBackground(colorScheme)
      .modifier(
        TabRootHeader(title: TrainCopy.screenTitle) {
          SettingsToolbarButton(id: "train-settings", action: openSettings)
        }
      )
      .fullScreenCover(isPresented: $presentation.isPresented) {
        TrainWorkoutCover(
          finishModel: finishModel, current: presentation.replacement ?? active,
          existingPath: presentation.replacement == nil ? activePreviewPath : nil,
          history: history, done: { Task { await leaveWorkout(false) } },
          repeatWorkout: { requestStart(.repeatLast($0)) },
          routineSaved: { routines.remember($0) },
          discard: { await discardActiveWorkout(startNew: false, scope: $0) }
        )
        .environment(\.workoutVault, workoutVault)
        .modifier(discardAlert(inCover: true))
        .modifier(WorkoutStartAlert(message: $routineMessage, isVisible: presentation.isPresented))
      }
      .task(id: activePreviewPath) {
        if activePreviewPath != nil {
          presentation.isPresented = true
        }
      }
      .modifier(PendingRepeatStart(request: startRequest) { requestStart($0) })
      .modifier(
        SnapshotTrainLink(
          inspection: inspectionState, vaultURL: vaultURL, active: active,
          finishModel: finishModel, presentation: presentation)
      )
      .modifier(
        SnapshotTrainReadyMarker(
          readiness: SnapshotTrainReadiness(
            inspection: inspectionState, historyLoaded: history.isLoaded,
            loadedRoutines: loadedRoutines))
      )
      .onChange(of: vaultURL) { _, _ in
        routines.reset()
        loadedRoutines = []
      }
  }

  private var scrollContent: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 20) {
        if editAcknowledgement != .idle {
          EditStatusView(
            acknowledgement: editAcknowledgement,
            reload: reloadEdit,
            retry: retryEdit,
            discard: discardEdit
          )
        }
        if vaultURL != nil {
          selectedContent
        } else {
          TrainVaultSetup(
            accessMessage: accessMessage, chooseVault: chooseVault,
            createVaultOnDevice: createVaultOnDevice)
        }
      }
      .tabContentColumn()
      .padding(.top, 8)
      .padding(.bottom, 24)
    }
  }

  private var selectedContent: some View {
    VStack(alignment: .leading, spacing: 16) {
      if let accessMessage {
        failureText(accessMessage)
      }
      inspectionContent
    }
  }

  @ViewBuilder
  private var inspectionContent: some View {
    switch inspectionState {
    case .idle, .scanning:
      ProgressView()
        .tint(DesignTokens.color(.ink2, scheme: colorScheme))
        .accessibilityLabel(TrainCopy.reading)
    case .ready(let summary):
      readyContent(summary)
    case .failed(let message):
      if message != accessMessage {
        failureText(message)
      }
      Button(TrainCopy.chooseVault, action: chooseVault)
        .buttonStyle(.syntaxPrimary(fullWidth: true))
    }
  }

  private func readyContent(_ summary: VaultSummary) -> some View {
    let names = routines.listed(summary.routineNames)
    return VStack(alignment: .leading, spacing: 16) {
      TrainUpNextSection(
        store: upNext, vaultURL: vaultURL, start: requestStart, failed: { routineMessage = $0 },
        routineSaved: { routines.remember($0) }
      )
      .disabled(startingWorkout)
      startWorkoutButton
      if let plan = repeatPlan {
        RepeatLastButton { requestStart(.repeatLast(plan)) }
          .disabled(startingWorkout)
      }
      WeeklyActivityStrip(
        activity: WeeklyActivity.week(today: .now) { day in
          workoutIndex.snapshot?.trainedDays.contains(day) == true
        },
        onSelectDay: { day in
          if !workouts(forDayKey: day.dayKey).isEmpty { selectedWeekDay = day }
        },
        onOpenStats: openHistoryStats
      )
      routineSection(names)
    }
  }

  @ViewBuilder
  private var startWorkoutButton: some View {
    let button = Button {
      requestStart(.empty)
    } label: {
      Label(TrainCopy.startWorkout, systemImage: "plus")
    }
    .disabled(startingWorkout)
    .accessibilityLabel(TrainCopy.startWorkout)
    .accessibilityIdentifier("train-start-workout")
    if upNext.hasPlan {
      button.buttonStyle(.syntaxSecondary(fullWidth: true))
    } else {
      button.buttonStyle(.syntaxPrimary(fullWidth: true))
    }
  }

  private func workouts(forDayKey key: String) -> [HistoryWorkout] {
    guard let snapshot = workoutIndex.snapshot else { return [] }
    return (snapshot.filesByDay[key] ?? []).compactMap { snapshot.workouts[$0] }
  }

  private func routineSection(_ names: [String]) -> some View {
    TrainRoutineSection(
      names: names, routines: routines, vaultURL: vaultURL,
      start: { requestStart(.routine($0, $1)) },
      loaded: { loadedRoutines.insert($0) },
      deleted: { Task { _ = await refreshSummary() } }
    )
  }

}

extension TrainView {
  private var repeatPlan: RepeatLastPlan? {
    let open = (presentation.replacement ?? active)?.relativePath ?? activePreviewPath
    return RepeatLastPlan.pick(workoutIndex.snapshot?.repeatCandidates ?? [], excludingPath: open)
  }

  private func requestStart(_ choice: TrainStartChoice?) {
    guard !startingWorkout, !discardingWorkout else { return }
    if case .calendar(_, let root) = choice {
      guard vaultURL == root, canStartCalendarWorkout else { return }
    }
    pendingStart = choice
    let current = presentation.replacement ?? active
    let path = current?.relativePath
    let busy =
      (path != nil || current?.setTimer.timer.set != nil
        || (current?.isStaged == true && current?.pendingSetLog != nil))
      && finishModel?.summary == nil
    guard prompt.requestNewWorkout(hasActiveWorkout: busy, path: path) else { return }
    let selected = pendingStart
    pendingStart = nil
    if let selected {
      Task { await begin(selected) }
    } else {
      presentation.isPresented = true
    }
  }

  private var canStartCalendarWorkout: Bool {
    let current = presentation.replacement ?? active
    return current?.hasWorkout == false && current?.setTimer.timer.set == nil
      && finishModel?.summary == nil && !presentation.isPresented
  }

  private func begin(_ choice: TrainStartChoice) async {
    guard !startingWorkout, let workoutVault else { return }
    if case .calendar(_, let root) = choice {
      guard vaultURL == root, canStartCalendarWorkout else { return }
    }
    startingWorkout = true
    defer { startingWorkout = false }
    let starter = TrainStart(vault: workoutVault)
    let hasSummary = finishModel?.summary != nil
    let finished = presentation.replacement ?? active
    let replacement = hasSummary ? makeActive?() : nil
    let result = await starter.begin(choice) { hasSummary ? replacement : sessionForNewWorkout() }
    if hasSummary {
      guard finishModel?.summary != nil, finished === (presentation.replacement ?? active)
      else { return }
    }
    switch result {
    case .started:
      if let replacement {
        await leaveWorkout(presentation.isPresented, replacement: replacement)
      }
      presentation.isPresented = true
    case .failed(let message): routineMessage = message
    case .noSession: routineMessage = "Could not start a workout."
    }
  }

  private func sessionForNewWorkout() -> ActiveWorkoutModel? {
    if let current = presentation.replacement ?? active, current.isStaged,
      let replacement = makeActive?()
    {
      current.resetAfterWorkout()
      presentation.replacement = replacement
      publishHistory()
    }
    return presentation.replacement ?? active
  }

  private func clearStaleSession() {
    finishModel?.reset()
    discardFailure = nil
    VaultSwitchCleanup.clear(
      presentation: presentation, stale: presentation.replacement ?? active,
      makeActive: makeActive)
  }

  private func leaveWorkout(
    _ startNew: Bool, replacement: ActiveWorkoutModel? = nil, refreshSummaryAfter: Bool = true
  ) async {
    let current = presentation.replacement ?? active
    await current?.resetAfterWorkout()?.value
    guard current === (presentation.replacement ?? active) else { return }
    finishModel?.reset()
    presentation.replacement = replacement ?? makeActive?()
    publishHistory()
    historyRevision += 1
    presentation.isPresented = startNew
    if refreshSummaryAfter { Task { _ = await refreshSummary() } }
  }

  private func discardActiveWorkout(
    startNew: Bool, scope: WorkoutDiscardScope, force: Bool = false
  ) async {
    guard !discardingWorkout else { return }
    discardingWorkout = true
    defer { discardingWorkout = false }
    let current = presentation.replacement ?? active
    let root = vaultURL
    await current?.prepareToClose()
    defer { current?.isClosing = false }
    guard root == vaultURL, current === (presentation.replacement ?? active),
      force || scope == .includingLoggedSets || current?.hasLoggedSets != true
    else { return }
    let path = current?.relativePath ?? activePreviewPath
    let failure = force ? nil : await discardFailureMessage(current, path: path)
    guard root == vaultURL, current === (presentation.replacement ?? active) else { return }
    if let failure {
      discardFailure = WorkoutDiscardFailure(
        message: failure, startNew: startNew, scope: scope)
      return
    }
    prompt.noteDiscarded(path)
    UpNextLink().clear()
    ScheduleLink().clear()
    let choice = startNew ? pendingStart : nil
    pendingStart = nil
    await leaveWorkout(startNew && choice == nil, refreshSummaryAfter: choice == nil)
    if let choice {
      await begin(choice)
      Task { _ = await refreshSummary() }
    }
  }

  private func discardFailureMessage(_ model: ActiveWorkoutModel?, path: String?) async -> String? {
    if model?.isStaged == true, model?.pendingSetLog != nil {
      return model?.acknowledgement.statusContent.message
    }
    guard let path else { return nil }
    guard let workoutVault, let vaultURL else { return HistoryDeleteCopy.noVault }
    let session = workoutIndex.sessionID
    let result = await workoutVault.deleteWorkout(relativePath: path, root: vaultURL)
    if result == .deleted {
      await workoutIndex.removeOptimistically(
        (path as NSString).lastPathComponent, session: session)
    }
    return HistoryDeleteCopy.message(for: result)
  }

  private func discardAlert(inCover: Bool) -> WorkoutDiscardErrorAlert {
    WorkoutDiscardErrorAlert(
      failure: $discardFailure, isVisible: presentation.isPresented == inCover,
      retry: discardActiveWorkout)
  }

  private func publishHistory() {
    (presentation.replacement ?? active)?.setDefaults.read(history: history, rememberedStore: .live)
  }

  private func failureText(_ message: String) -> some View {
    Text(message)
      .font(DesignTokens.font(.body))
      .foregroundStyle(DesignTokens.color(.red, scheme: colorScheme))
      .fixedSize(horizontal: false, vertical: true)
      .accessibilityAddTraits(.updatesFrequently)
  }
}
