import SwiftUI

struct ExerciseSetRows: View {
  @ObservedObject var workout: ActiveWorkoutModel
  let exercise: ExerciseRecord
  @Environment(ExerciseHistoryIndex.self) private var history
  @Environment(GymKeypadState.self) private var keypad: GymKeypadState?
  @State private var focus: ExerciseFocusModel?

  var body: some View {
    // A new exercise has no set rows. An empty view never appears, so the
    // focus card has to be created from the task, not from onAppear.
    VStack(alignment: .leading, spacing: 0) {
      rows
    }
    .task(id: syncToken) { sync() }
  }

  private var syncToken: String {
    let digest = workout.readDigest ?? ""
    let mode = workout.setDefaults.loggingModes[exercise.index]?.rawValue ?? ""
    let distUnit = workout.setDefaults.distanceUnits[exercise.index]?.rawValue ?? ""
    let parts = [
      "\(exercise.index)", exercise.name, "\(workout.draft.exerciseIndex)", digest,
      "\(exercise.sets.count)", "\(history.generation)",
      "\(workout.pendingAddSet.map(String.init) ?? "")",
      mode, distUnit,
    ]
    return parts.joined(separator: "-")
  }

  private var occurrence: Int {
    ExerciseHistoryLookup.occurrence(of: exercise, in: workout.document?.exercises ?? [])
  }

  @ViewBuilder
  private var rows: some View {
    if exercise.index == workout.draft.exerciseIndex, let focus {
      ExerciseFocusView(model: focus)
    } else {
      ExerciseStaticTable(
        model: workout, exercise: exercise, occurrence: occurrence, focusField: focusField)
    }
  }

  private func focusField(_ field: FocusField) {
    workout.selectExercise(exercise.index)
    sync()
    guard let focus, focus.exercise.index == exercise.index else { return }
    if focus.state(at: field.row) == .completed { focus.beginEdit(at: field.row) }
    keypad?.focus(field, in: focus)
  }

  private func sync() {
    guard exercise.index == workout.draft.exerciseIndex else {
      if !workout.isEditingSavedWorkout { focus = nil }
      return
    }
    guard let current = workout.currentExercise, current.index == exercise.index else {
      focus = nil
      return
    }
    if let focus, focus.exercise.index == current.index, focus.exercise.name == current.name {
      let previousCount = focus.exercise.sets.count
      if current.sets.count > previousCount {
        for slot in previousCount..<current.sets.count { focus.overlays[slot] = nil }
      }
      focus.exercise = current
      focus.occurrence = occurrence
      focus.defaults = preparedDefaults()
      addRequestedSet()
      return
    }
    let created = makeFocus(for: current)
    focus = created
    if !workout.isEditingSavedWorkout { workout.setTimer.bind(created) }
    addRequestedSet()
  }

  private func addRequestedSet() {
    guard workout.pendingAddSet == exercise.index, let focus else { return }
    workout.pendingAddSet = nil
    focus.addSet()
  }

  private func makeFocus(for current: ExerciseRecord) -> ExerciseFocusModel {
    let created = ExerciseFocusModel(
      exercise: current,
      defaults: preparedDefaults(),
      occurrence: occurrence,
      overlays: workout.session?.drafts(for: current.index) ?? [:]
    )
    workout.bindFocusDrafts(created)
    created.send = { [weak created, weak workout, history] command in
      guard let created, let workout, await workout.applyFocusCommand(command) else { return false }
      created.defaults = Self.preparedDefaults(workout, history: history, name: current.name)
      guard let current = workout.currentExercise, current.index == created.exercise.index else {
        return true
      }
      created.exercise = current
      return true
    }
    return created
  }

  private func preparedDefaults() -> SetDefaults {
    Self.preparedDefaults(workout, history: history, name: exercise.name)
  }

  private static func preparedDefaults(
    _ workout: ActiveWorkoutModel, history: ExerciseHistoryIndex, name: String
  ) -> SetDefaults {
    var defaults = workout.setDefaults
    defaults.read(history: history, rememberedStore: .live)
    let name = name.lowercased()
    if defaults.remembered[name] == nil, let stored = defaults.rememberedStore.value(for: name) {
      defaults.remembered[name] = stored
    }
    return defaults
  }
}

struct ExerciseStaticTable: View {
  @ObservedObject var model: ActiveWorkoutModel
  let exercise: ExerciseRecord
  let occurrence: Int
  let focusField: (FocusField) -> Void
  @Environment(ExerciseHistoryIndex.self) private var history
  @Environment(GymKeypadState.self) private var keypad: GymKeypadState?
  @State private var logging = false
  private let metrics = SetTableMetrics()

  var body: some View {
    let previous = history.previousSessionSets(for: exercise.name, occurrence: occurrence)
    let target = targetDraft
    let pending = model.session?.drafts(for: exercise.index) ?? [:]
    let openIndex = exercise.sets.count
    let suggested = StaticSetPrefill.draft(
      for: exercise, at: openIndex, previousSessionSets: previous, targetDraft: target,
      mode: model.setDefaults.loggingModeOverride(for: exercise))
    let open = pending[openIndex]?.applied(
      to: suggested ?? SetEntryDraft(exerciseIndex: exercise.index))
    let kind = tableKind(draft: open ?? suggested)
    VStack(alignment: .leading, spacing: DesignTokens.Spacing.xs) {
      ForEach(0..<rowCount, id: \.self) { index in
        row(index, kind: kind, previousSets: previous, target: target, pending: pending)
      }
    }
  }

  private var rowCount: Int {
    max(model.targetSetCount(for: exercise), exercise.sets.count)
  }

  private var targetDraft: SetEntryDraft? {
    var defaults = model.setDefaults
    let number = ExerciseHistoryLookup.workingSetNumber(at: exercise.sets.count, in: exercise)
    guard defaults.prescription(for: exercise, setNumber: number) != nil else { return nil }
    defaults.read(history: history, rememberedStore: .live)
    return defaults.prefilled(
      SetEntryDraft(), for: exercise.index, in: model.document?.exercises ?? [])
  }

  private func tableKind(draft: SetEntryDraft?) -> SetTableKind {
    let modeOverride = model.setDefaults.loggingModeOverride(for: exercise)
    let dist = model.setDefaults.distanceUnit(for: exercise)
    guard let draft else {
      return SetTableKind.resolve(
        exercise: exercise, modeOverride: modeOverride, distanceUnitOverride: dist)
    }
    if let modeOverride {
      return SetTableKind.resolve(
        cardio: modeOverride == .distTime,
        timed: modeOverride == .timed,
        loadedDistance: modeOverride == .loadDist,
        distanceUnit: dist,
        draft: draft
      )
    }
    return SetTableKind.resolve(
      cardio: FocusExerciseKind.isCardio(exercise),
      timed: FocusExerciseKind.isTimedOnly(exercise),
      loadedDistance: FocusExerciseKind.isLoadedDistance(exercise),
      distanceUnit: dist,
      draft: draft
    )
  }

  private func row(
    _ index: Int, kind: SetTableKind, previousSets: [SetRecord], target: SetEntryDraft?,
    pending: [Int: SetEntryDraft]
  ) -> some View {
    let logged = exercise.sets.focusElement(at: index)
    let draftWarmup = { pending[$0]?.warmup ?? false }
    let previous = ExerciseHistoryLookup.previousWorkingSet(
      at: index, in: exercise, previousSets: previousSets, warmupAt: draftWarmup)
    let suggested = StaticSetPrefill.draft(
      for: exercise, at: index, previousSessionSets: previousSets, targetDraft: target,
      mode: model.setDefaults.loggingModeOverride(for: exercise))
    let openIndex = exercise.sets.count
    let base = suggested ?? SetEntryDraft(exerciseIndex: exercise.index)
    let active = pending[openIndex]?.applied(to: target ?? base)
    let prefill =
      pending[index]?.applied(to: index == openIndex ? base : active ?? base)
      ?? active ?? suggested
    let shown = logged.map { SetEntryDraft.from(set: $0, exerciseIndex: exercise.index) } ?? prefill
    return StaticSetRow(
      exerciseName: exercise.name,
      number: ExerciseHistoryLookup.workingSetNumber(
        at: index, in: exercise, warmupAt: draftWarmup),
      warmup: logged?.warmup ?? pending[index]?.warmup ?? false,
      previous: previous.map(FocusSetText.line(for:)),
      cells: shown.map { FocusSetText.cells(for: $0, kind: kind) }
        ?? Array(repeating: "", count: kind.valueHeaders.count),
      headers: kind.valueHeaders,
      done: logged != nil,
      metrics: metrics,
      onSelect: {
        keypad?.dismiss()
        model.selectExercise(exercise.index)
      },
      onField: { column in
        keypad?.dismiss()
        focusField(
          kind.field(inColumn: column, row: index, bodyweight: shown?.bodyweight == true))
      },
      onCheck: checkAction(index: index, prefill: prefill, kind: kind)
    )
  }

  // Only the next open row logs, and only once per tap, so sets still land in order.
  private func checkAction(
    index: Int, prefill: SetEntryDraft?, kind: SetTableKind
  ) -> (() -> Void)? {
    let isCardio: Bool
    let isLoaded: Bool
    switch kind {
    case .cardio:
      isCardio = true
      isLoaded = false
    case .loadedDistance:
      isCardio = false
      isLoaded = true
    default:
      isCardio = false
      isLoaded = false
    }
    guard index == exercise.sets.count,
      let draft = prefill?.preparedForEntry(
        cardio: isCardio, timed: kind == .timed, loadedDistance: isLoaded),
      draft.spec() != nil
    else { return nil }
    return {
      guard !logging else { return }
      keypad?.dismiss()
      logging = true
      Task {
        await model.logPrefilledSet(draft)
        logging = false
      }
    }
  }
}

private struct StaticSetRow: View {
  let exerciseName: String
  let number: Int
  let warmup: Bool
  let previous: String?
  let cells: [String]
  let headers: [String]
  let done: Bool
  let metrics: SetTableMetrics
  var onSelect: () -> Void
  var onField: (Int) -> Void
  var onCheck: (() -> Void)?

  @PaletteScheme private var colorScheme

  var body: some View {
    HStack(alignment: metrics.stacksValues ? .top : .center, spacing: metrics.spacing) {
      valuesLayout { values }
      if done {
        checkButton(action: { onField(0) }, label: "Edit \(exerciseName) set \(number)")
      } else if let onCheck {
        checkButton(action: onCheck, label: String(localized: "Log set \(number)"))
      } else {
        checkLabel.accessibilityHidden(true)
      }
    }
    .padding(.horizontal, DesignTokens.Spacing.sm)
    .frame(minHeight: metrics.row)
    .background(
      RoundedRectangle(cornerRadius: 8, style: .continuous)
        .fill(SetRowTint.color(for: done ? .completed : .notStarted, scheme: colorScheme))
    )
  }

  private func checkButton(action: @escaping () -> Void, label: String) -> some View {
    Button {
      checkTaps += 1
      action()
    } label: {
      checkLabel
    }
    .buttonStyle(.syntaxPressable)
    .sensoryFeedback(.impact(weight: .medium), trigger: checkTaps)
    .accessibilityLabel(label)
    .accessibilityIdentifier("static-set-check-\(number - 1)")
  }

  private var valuesLayout: AnyLayout {
    metrics.stacksValues
      ? AnyLayout(VStackLayout(alignment: .leading, spacing: metrics.spacing))
      : AnyLayout(HStackLayout(spacing: metrics.spacing))
  }

  @ViewBuilder
  private var values: some View {
    selectExercise {
      SetNumberCell(number: number, warmup: warmup)
        .frame(width: metrics.stacksValues ? nil : metrics.set)
    }
    SetValueColumn(title: "PREVIOUS", stacked: metrics.stacksValues) {
      selectExercise {
        Text(previous ?? "—")
          .font(DesignTokens.font(.numeric))
          .lineLimit(metrics.stacksValues ? nil : 1)
          .minimumScaleFactor(0.7)
          .foregroundStyle(DesignTokens.color(.ink3, scheme: colorScheme))
          .frame(maxWidth: .infinity, alignment: metrics.stacksValues ? .leading : .center)
      }
    }
    ForEach(Array(cells.enumerated()), id: \.offset) { cell in
      SetValueColumn(title: headers[cell.offset], stacked: metrics.stacksValues) {
        Button {
          onField(cell.offset)
        } label: {
          SetValueText(text: cell.element, width: metrics.valueWidth, muted: !done)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(headers[cell.offset])
        .accessibilityValue(cell.element)
      }
    }
  }

  private func selectExercise<Content: View>(@ViewBuilder content: () -> Content) -> some View {
    Button(action: onSelect, label: content)
      .buttonStyle(.plain)
  }

  @State private var checkTaps = 0

  private var checkLabel: some View {
    SetCheckLabel(done: done, size: metrics.tile, dimmed: !done && onCheck == nil)
  }
}
