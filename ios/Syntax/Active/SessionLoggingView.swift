import SwiftUI

struct SessionLoggingView: View {
  @ObservedObject var model: ActiveWorkoutModel
  var heading: String
  @Binding var showsSessionNote: Bool
  let close: () -> Void

  @PaletteScheme private var colorScheme
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  @Environment(\.scenePhase) private var scenePhase
  @Environment(\.workoutVault) private var vault
  @Environment(\.workoutFinish) private var finishModel
  private var setTimer: SessionSetTimer { model.setTimer }
  private var notifications: RestNotifications { setTimer.notifications }
  private var timer: RestTimerModel { model.liveWorkout.restTimer }
  @State private var customNames = ExerciseNameIndex([])
  @State private var sheet: SessionSheet?
  @State private var query = ""
  @State private var undoArrangement: ArrangementUndo?
  @State private var pendingUndo: ArrangementUndo?

  @State private var failedUndo = false
  @State private var scrollTarget: UInt32?
  @State private var showsRename = false
  @State private var renameText = ""
  @State private var confirmsFinish = false
  @State private var keypad = GymKeypadState()

  init(
    model: ActiveWorkoutModel, heading: String, showsSessionNote: Binding<Bool>,
    close: @escaping () -> Void
  ) {
    self.model = model
    self.heading = heading
    _showsSessionNote = showsSessionNote
    self.close = close
  }

  var body: some View {
    @Bindable var keypad = keypad
    exerciseScroll
      .syntaxScreenBackground(colorScheme)
      .environment(keypad)
      .environment(\.startSetTimer, model.isEditingSavedWorkout ? nil : startSetTimer)
      .toolbar { toolbar }
      .navigationBarTitleDisplayMode(.inline)
      .environment(\.presentExerciseSheet) { present(.card($0)) }
      .sheet(item: $sheet, onDismiss: showPendingUndo) { sheetContent($0) }
      .onChange(of: keypad.plateRequest?.id) { _, _ in
        guard let request = keypad.plateRequest else { return }
        keypad.plateRequest = nil
        sheet = .plates(request)
      }
      .modifier(SnapshotAppearMarker(screen: .active))
      .modifier(SnapshotAppearMarker(screen: .activeLogged))
      .modifier(SnapshotSheetOpener(screen: .addExercise, isPresented: $sheet.showsAdder))
      .modifier(SnapshotPlateCalculator())
      .modifier(
        RestNotificationAlerts(notifications: notifications, rest: timer, setTimer: setTimer.timer)
      )
      .alert("Could not undo order", isPresented: $failedUndo) { Button("OK", role: .cancel) {} }
      .onAppear { model.liveWorkout.activate() }
      .onChange(of: scenePhase) { _, phase in
        if phase == .active { model.liveWorkout.requestRefresh() }
      }
      .modifier(renamePrompt)
      .modifier(finishPrompt)
      .task(id: undoArrangement?.id) {
        guard undoArrangement != nil else { return }
        do { try await Task.sleep(for: .seconds(5)) } catch { return }
        undoArrangement = nil
      }
      .task(id: sheet?.isAdder == true) { await reloadCustomNames() }
  }

  @ViewBuilder
  private func sheetContent(_ shown: SessionSheet) -> some View {
    switch shown {
    case .adder:
      AddExerciseSheet(query: $query) { names in
        sheet = nil
        query = ""
        Task { await append(names) }
      }
      .modifier(SnapshotAppearMarker(screen: .addExercise))
    case .plates(let request):
      PlateCalculatorSheet(initialWeight: request.weight, unit: request.unit, apply: request.apply)
    case .arrange:
      ArrangeExercisesSheet(model: model) { before, after in
        pendingUndo = ArrangementUndo(before: before, after: after)
      }
    case .superset(let anchor):
      CreateSupersetSheet(model: model, anchor: anchor)
    case .card(let card):
      ExerciseCardSheetView(sheet: card, model: model) { sheet = nil }
    }
  }

  private func showPendingUndo() {
    guard let pendingUndo else { return }
    undoArrangement = pendingUndo
    self.pendingUndo = nil
  }

  private func present(_ next: SessionSheet) {
    keypad.dismiss()
    sheet = next
  }

  private var exerciseScroll: some View {
    ScrollViewReader { proxy in
      ScrollView {
        content
          .frame(maxWidth: 680, alignment: .leading)
          .frame(maxWidth: .infinity)
          .padding(.horizontal, DesignTokens.Spacing.lg)
          .padding(.top, DesignTokens.Spacing.sm)
          .padding(.bottom, DesignTokens.Spacing.xl)
      }
      .scrollDismissesKeyboard(.interactively)
      .safeAreaInset(edge: .bottom, spacing: 0) {
        VStack(spacing: 0) {
          if let undo = visibleUndo {
            ArrangementUndoToast {
              undoArrangement = nil
              Task {
                failedUndo =
                  !(await model.applyArrangement(
                    undo.before, replacing: undo.after, reduceMotion: reduceMotion))
              }
            }
          }
          bottomDock
        }
        .animation(reduceMotion ? nil : .snappy(duration: 0.25), value: visibleUndo?.id)
      }
      .modifier(GymKeypadScroll(keypad: keypad, proxy: proxy))
      .onChange(of: scrollTarget) { _, target in
        guard let target else { return }
        withAnimation { proxy.scrollTo(target, anchor: .top) }
        scrollTarget = nil
      }
    }
  }

  private var bottomDock: some View {
    VStack(spacing: 0) {
      if !keypad.isVisible && !setTimer.blocksEntry {
        supersetNextButton
          .transition(.move(edge: .bottom).combined(with: .opacity))
      }
      SessionRestDock(
        model: model, timer: timer, notifications: notifications,
        keypad: keypad)
      if setTimer.timer.set != nil {
        SetTimerDock(timer: setTimer.timer, notifications: notifications, cancel: setTimer.cancel) {
          log in
          Task { await setTimer.finish(in: model, log: log) }
        }
        .transition(.move(edge: .bottom).combined(with: .opacity))
      }
    }
    .animation(.snappy, value: setTimer.blocksEntry)
    .animation(.snappy, value: setTimer.timer.set != nil)
    .animation(.snappy, value: keypad.isVisible)
  }

  private func startSetTimer(in focus: ExerciseFocusModel, at index: Int) {
    Task { await setTimer.start(in: focus, at: index, workout: model, rest: timer, keypad: keypad) }
  }

  private func reloadCustomNames() async {
    guard sheet?.isAdder != true else { return }
    let exercises = await CustomExerciseStore.load(from: vault)
    guard !Task.isCancelled else { return }
    customNames = ExerciseNameIndex(exercises)
  }

  private var renamePrompt: WorkoutRenamePrompt {
    WorkoutRenamePrompt(isPresented: $showsRename, text: $renameText) { title in
      Task { await model.renameWorkout(to: title) }
    }
  }

  private var finishPrompt: FinishConfirmPrompt {
    FinishConfirmPrompt(isPresented: $confirmsFinish, unlogged: model.unloggedSetCount) {
      Task { await model.finish(using: finishModel) }
    }
  }

  private var canRequestFinish: Bool {
    model.canFinishWorkout && model.readOnlyReasons == nil && !setTimer.isLogging
      && !model.isFinishing
  }

  private func requestFinish() {
    guard canRequestFinish else { return }
    if model.unloggedSetCount > 0 {
      keypad.dismiss()
      confirmsFinish = true
    } else {
      Task { await model.finish(using: finishModel) }
    }
  }

  private func beginRename() {
    keypad.dismiss()
    renameText = heading
    showsRename = true
  }

  @ToolbarContentBuilder
  private var toolbar: some ToolbarContent {
    ToolbarItem(placement: .topBarLeading) {
      WorkoutExitButton(close: model.canCloseEmptyWorkout ? close : nil) { !model.isClosing }
        .disabled(model.isSavingFirstSet)
    }
    ToolbarItem(placement: .principal) {
      WorkoutHeaderView(
        title: heading, startedAt: model.session?.startedAt,
        acknowledgement: model.acknowledgement,
        rename: model.readOnlyReasons == nil && model.session != nil && !setTimer.blocksEntry
          ? beginRename : nil)
    }
    if model.session != nil {
      ToolbarItem(placement: .topBarTrailing) {
        WorkoutFinishButton(enabled: canRequestFinish, finish: requestFinish)
          .fixedSize()
      }
      .ownGlassBackground()
    }
  }

}

extension SessionLoggingView {
  private var content: some View {
    VStack(alignment: .leading, spacing: DesignTokens.Spacing.md) {
      if let reasons = model.readOnlyReasons {
        ReadOnlyWorkoutNotice(reasons: reasons)
      }
      if let note = model.sessionNote {
        Button {
          keypad.dismiss()
          showsSessionNote = true
        } label: {
          WorkoutNoteCard(note: note)
        }
        .buttonStyle(.plain)
        .disabled(!model.canEditWorkoutHeader || setTimer.blocksEntry)
        .accessibilityHint("Edit session note")
        .accessibilityIdentifier("active-session-note")
      }
      if showsEditStatus {
        EditStatusView(
          acknowledgement: model.acknowledgement,
          reload: { Task { await model.reload() } },
          retry: { Task { await model.retry() } },
          discard: { Task { await model.finishReview() } }
        )
        .syntaxCard(padding: DesignTokens.Spacing.md)
      }
      sessionBody.disabled(model.readOnlyReasons != nil || !model.canLogSet)
    }
    .padding(.bottom, PlanRowsLayout.bottomClearance(for: dynamicTypeSize))
  }

  private var showsEditStatus: Bool {
    switch model.acknowledgement {
    case .pending(let notice): notice.commandID != nil && !model.isSavingFirstSet
    case .idle, .saved: false
    case .conflict, .needsReview, .failed: true
    }
  }

  @ViewBuilder
  private var sessionBody: some View {
    if model.queuedExercises.isEmpty {
      emptyState
    } else {
      ForEach(model.queuedExercises, id: \.index) { exercise in
        exerciseCard(exercise)
      }
    }
    addButton.disabled(setTimer.blocksEntry)
  }

  @ViewBuilder
  private var supersetNextButton: some View {
    if let next = model.nextSupersetExercise,
      let exercise = model.queuedExercises.first(where: { $0.index == next })
    {
      Button {
        showExercise(next)
      } label: {
        Label("Next: \(exercise.name)", systemImage: "arrow.right")
      }
      .buttonStyle(.syntaxSecondary(fullWidth: true))
      .padding(.horizontal, DesignTokens.Spacing.lg)
      .padding(.vertical, DesignTokens.Spacing.sm)
      .background(.bar)
      .accessibilityIdentifier("superset-next")
    }
  }

  private func exerciseCard(_ exercise: ExerciseRecord) -> some View {
    ExerciseCard(
      model: model, exercise: exercise, resting: timer.deadline != nil,
      catalogExercise: ExerciseIllustration.exercise(named: exercise.name, custom: customNames),
      doNext: { showExercise(exercise.index) },
      createSuperset: canCreateSuperset(with: exercise.index)
        ? { present(.superset(anchor: exercise.index)) } : nil,
      arrange: model.queuedExercises.count > 1 ? { present(.arrange) } : nil)
  }

  private func canCreateSuperset(with anchor: UInt32) -> Bool {
    model.queuedExercises.contains {
      $0.index != anchor && model.organization.superset(containing: $0.index) == nil
    }
  }

  private var visibleUndo: ArrangementUndo? {
    guard let undo = undoArrangement, model.queuedExercises.map(\.index) == undo.after else {
      return nil
    }
    return undo
  }

  private func showExercise(_ index: UInt32) {
    keypad.dismiss()
    Task {
      await model.queue.turn.acquire()
      model.showExercise(index)
      scrollTarget = index
      await model.queue.turn.release()
    }
  }

  private var emptyState: some View {
    Image(systemName: "dumbbell")
      .font(.system(size: 34, weight: .light))
      .foregroundStyle(DesignTokens.color(.ink3, scheme: colorScheme))
      .frame(maxWidth: .infinity)
      .padding(.top, 72)
      .padding(.bottom, DesignTokens.Spacing.lg)
      .accessibilityIdentifier("active-empty-exercises")
  }

  private var addButton: some View {
    Button {
      present(.adder)
    } label: {
      Label("Add exercise", systemImage: "plus")
    }
    .buttonStyle(.syntaxPrimary(fullWidth: true))
    .accessibilityLabel("Add exercise")
    .accessibilityIdentifier("add-exercise")
  }

  private func append(_ names: [String]) async {
    let shown = model.queuedExercises.map(\.index)
    let focus = model.draft.exerciseIndex
    guard let first = await model.appendExercises(names) else { return }
    let added = (model.document?.exercises ?? []).map(\.index).filter { $0 >= first }
    model.queue.order = QueueInsert.inserting(added, after: focus, order: shown)
    model.selectExercise(first)
    scrollTarget = first
  }

}
