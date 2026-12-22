import SwiftUI

struct FocusSetRowView: View {
  @Bindable var model: ExerciseFocusModel
  var index: Int
  var kind: SetTableKind
  @Environment(GymKeypadState.self) private var keypad: GymKeypadState?
  @PaletteScheme private var colorScheme
  @Environment(\.colorSchemeContrast) private var contrast
  @Environment(\.isEnabled) private var isEnabled
  @State private var loggedCount = 0
  @State private var checkTaps = 0
  private let metrics = SetTableMetrics()

  var body: some View {
    let swipe = swipeConfig
    SwipeableSetRow(
      id: SetRowID(exercise: model.exercise.index, row: index),
      actionTitle: swipe?.title,
      actionSymbol: swipe?.symbol ?? "trash",
      actionIdentifier: swipe?.id ?? "",
      allowsFullSwipe: model.state(at: index) != .completed,
      onAction: swipe?.action ?? {}
    ) {
      rowBody
    }
    .sensoryFeedback(.success, trigger: loggedCount)
    .sensoryFeedback(.impact(weight: .medium), trigger: checkTaps)
  }

  private var rowBody: some View {
    VStack(alignment: .trailing, spacing: 4) {
      rowContent
      if let pace {
        paceText(pace)
      }
      if let line = model.annotation(at: index).line {
        annotationText(line)
      }
    }
    .padding(.horizontal, DesignTokens.Spacing.sm)
    .padding(.vertical, isEntry ? DesignTokens.Spacing.sm : 2)
    .frame(minHeight: metrics.row)
    .background(rowBackground)
    .overlay { contrastStroke }
  }

  @ViewBuilder
  private var rowContent: some View {
    if metrics.stacksValues {
      VStack(alignment: .leading, spacing: metrics.spacing) {
        HStack {
          numberCell
          Spacer(minLength: 0)
          checkButton
        }
        SetValueColumn(title: "PREVIOUS", stacked: true) { previousCell }
        values
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    } else {
      HStack(alignment: isEntry ? .bottom : .center, spacing: metrics.spacing) {
        numberCell.frame(width: metrics.set)
        previousCell
        values
        checkButton
      }
    }
  }

  @ViewBuilder
  private var numberCell: some View {
    let warmup = model.draft(at: index).warmup
    let number = model.workingSetNumber(at: index)
    if let policy = model.menuPolicy(at: index, readOnly: !isEnabled) {
      SetNumberCell(number: number, warmup: warmup) {
        FocusSetRowMenu(
          model: model, index: index, kind: kind, policy: policy, removed: dropShiftedFocus)
      }
    } else {
      SetNumberCell(number: number, warmup: warmup)
    }
  }

  private func dropShiftedFocus(from slot: Int) {
    if keypad?.activeFocus === model {
      keypad?.focusedField = keypad?.focusedField?.keptAfterRemoving(slot: slot)
    }
  }

  private var isEntry: Bool {
    model.editingIndex == index || model.state(at: index) == .current
      || (keypad?.activeFocus === model && keypad?.focusedField?.row == index)
  }

  @ViewBuilder
  private var values: some View {
    if isEntry {
      FocusSetEntry(model: model, index: index, kind: kind)
    } else if model.state(at: index) == .completed {
      ForEach(Array(FocusSetText.cells(for: shownDraft, kind: kind).enumerated()), id: \.offset) {
        cell in
        SetValueColumn(title: kind.valueHeaders[cell.offset], stacked: metrics.stacksValues) {
          Button {
            beginEdit(column: cell.offset)
          } label: {
            SetValueText(text: cell.element, width: metrics.valueWidth, muted: false)
          }
          .buttonStyle(.plain)
        }
        .padding(.trailing, kind == .timed ? metrics.timerButtonSpace : 0)
      }
      .accessibilityIdentifier("focus-logged-set")
    } else {
      ForEach(Array(FocusSetText.cells(for: shownDraft, kind: kind).enumerated()), id: \.offset) {
        cell in
        SetValueColumn(title: kind.valueHeaders[cell.offset], stacked: metrics.stacksValues) {
          SetValueText(text: cell.element, width: metrics.valueWidth, muted: true)
        }
        .padding(.trailing, kind == .timed ? metrics.timerButtonSpace : 0)
      }
      .accessibilityIdentifier("focus-planned-set")
    }
  }

  private var shownDraft: SetEntryDraft {
    if let set = model.exercise.sets.focusElement(at: index) {
      return SetEntryDraft.from(set: set, exerciseIndex: model.exercise.index)
    }
    return model.draft(at: index)
  }

  private var previousCell: some View {
    let previous = model.previousWorkingSet(at: index)
    let line = previous.map(FocusSetText.line(for:))
    return Text(line ?? "—")
      .font(DesignTokens.font(.numeric))
      .lineLimit(metrics.stacksValues ? nil : 1)
      .minimumScaleFactor(0.7)
      .foregroundStyle(DesignTokens.color(.ink3, scheme: colorScheme))
      .padding(.horizontal, 4)
      .frame(
        maxWidth: .infinity, minHeight: 44, alignment: metrics.stacksValues ? .leading : .center
      )
      .accessibilityLabel(line.map { "Previous \($0)" } ?? "No previous set")
      .accessibilityIdentifier("focus-previous-\(index)")
  }

  private var checkButton: some View {
    let state = model.state(at: index)
    let editing = model.editingIndex == index
    let canLog = state == .current && !editing
    let planned = state == .notStarted && !editing
    return Button {
      if editing {
        Task {
          if await model.saveEdit(), keypad?.activeFocus === model { keypad?.dismiss() }
        }
      } else if canLog {
        checkTaps += 1
        Task { await logCurrent() }
      } else if state == .completed {
        beginEdit(column: 0)
      }
    } label: {
      SetCheckLabel(
        done: state == .completed && !editing, size: isEntry ? 44 : metrics.tile,
        dimmed: planned, expanded: isEntry
      )
      .keyframeAnimator(initialValue: 1.0, trigger: checkTaps) { label, scale in
        label.scaleEffect(scale)
      } keyframes: { _ in
        SpringKeyframe(0.82, duration: 0.08)
        SpringKeyframe(1.0, spring: .bouncy)
      }
    }
    .buttonStyle(.syntaxPressable)
    .disabled(planned || (isEntry && model.preparedDraft(at: index).spec() == nil))
    .accessibilityHidden(planned)
    .accessibilityLabel(checkLabel(state: state, editing: editing))
    .accessibilityIdentifier(canLog ? "active-log-set" : "focus-set-check-\(index)")
  }

  private func beginEdit(column: Int) {
    model.beginEdit(at: index)
    let field = kind.field(
      inColumn: column, row: index, bodyweight: model.draft(at: index).bodyweight)
    keypad?.focus(field, in: model)
  }

  private func checkLabel(state: FocusRowState, editing: Bool) -> String {
    let number = model.workingSetNumber(at: index)
    if editing { return "Save set \(number)" }
    if state == .completed { return "Edit completed set \(number)" }
    return "Log set \(number)"
  }

  private func logCurrent() async {
    if await model.logCurrent() {
      loggedCount += 1
      if keypad?.activeFocus === model { keypad?.dismiss() }
    }
  }
}

extension FocusSetRowView {
  private var swipeConfig: (title: String, symbol: String, id: String, action: () -> Void)? {
    guard isEnabled else { return nil }
    switch model.state(at: index) {
    case .current:
      return ("Clear", "eraser", "swipe-clear-set-\(index)", { model.clearDraft(at: index) })
    case .completed:
      return ("Delete", "trash", "swipe-delete-set-\(index)", { model.askToDelete(at: index) })
    case .notStarted:
      let policy = model.menuPolicy(at: index, readOnly: false)
      guard policy?.removal == .removeUpcoming else { return nil }
      return (
        "Remove", "minus", "swipe-remove-set-\(index)",
        {
          model.removeUpcoming(at: index)
          dropShiftedFocus(from: index)
        }
      )
    }
  }

  private var pace: String? {
    if isEntry, let distUnit = kind.distanceUnit {
      let draft = model.draft(at: index)
      guard !draft.duration.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
        return nil
      }
      let canonical = SetEntryDraft.withDefaultDistanceUnit(draft.distance, unit: distUnit)
      return FocusSetText.pace(distance: canonical, duration: draft.duration)
    }
    return model.exercise.sets.focusElement(at: index).flatMap(FocusSetText.pace(for:))
  }

  private func paceText(_ pace: String) -> some View {
    Text(pace)
      .font(DesignTokens.font(.caption).monospacedDigit())
      .foregroundStyle(DesignTokens.color(.ink2, scheme: colorScheme))
      .padding(.trailing, metrics.check + metrics.spacing)
      .accessibilityLabel("Pace \(pace)")
      .accessibilityIdentifier(isEntry ? "focus-entry-pace" : "focus-set-pace")
  }

  private func annotationText(_ line: String) -> some View {
    Text(line)
      .font(DesignTokens.font(.caption))
      .foregroundStyle(DesignTokens.color(.ink2, scheme: colorScheme))
      .lineLimit(2)
      .multilineTextAlignment(.leading)
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(.leading, metrics.set + metrics.spacing)
      .padding(.bottom, DesignTokens.Spacing.xs)
      .accessibilityIdentifier("focus-set-annotation")
  }

  private var rowBackground: some View {
    RoundedRectangle(cornerRadius: 8, style: .continuous)
      .fill(SetRowTint.color(for: model.state(at: index), scheme: colorScheme))
  }

  @ViewBuilder
  private var contrastStroke: some View {
    if model.style(at: index, highContrast: contrast == .increased) == .pendingHighContrast {
      RoundedRectangle(cornerRadius: 8, style: .continuous)
        .strokeBorder(DesignTokens.color(.ink1, scheme: colorScheme), lineWidth: 2)
        .allowsHitTesting(false)
    }
  }
}
