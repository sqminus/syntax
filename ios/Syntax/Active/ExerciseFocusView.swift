import SwiftUI

/// The editable set table for the exercise the lifter is working on.
struct ExerciseFocusView: View {
  @Bindable var model: ExerciseFocusModel
  @Environment(GymKeypadState.self) private var keypad: GymKeypadState?
  @PaletteScheme private var colorScheme
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var addSetTaps = 0

  var body: some View {
    VStack(alignment: .leading, spacing: DesignTokens.Spacing.xs) {
      SetTableHeader(kind: kind, onToggleDistanceUnit: distanceUnitToggle)
      ForEach(0..<model.rowCount, id: \.self) { index in
        FocusSetRowView(model: model, index: index, kind: kind(forRow: index))
          .id(SetRowID(exercise: model.exercise.index, row: index))
      }
      addSetButton
    }
    .prMomentOverlay(exercise: model.exercise)
    .alert(
      deletionTitle, isPresented: deletionPresented, presenting: model.pendingDeletion
    ) { pending in
      Button("Delete set \(model.workingSetNumber(at: pending.index))", role: .destructive) {
        Task { await confirmDeletion(pending) }
      }
      .accessibilityIdentifier("focus-delete-set-confirm")
      Button("Cancel", role: .cancel) { model.pendingDeletion = nil }
    } message: { _ in
      Text("This removes the logged set from the workout.")
    }
    .sheet(item: $model.noteTarget) { slot in
      SetNoteRpeSheet(
        setNumber: model.workingSetNumber(at: slot.index), initial: model.annotation(at: slot.index)
      ) {
        await model.saveAnnotation($0, at: slot.index)
      }
    }
  }

  private var deletionTitle: String {
    model.pendingDeletion.map { "Delete set \(model.workingSetNumber(at: $0.index))?" } ?? ""
  }

  private var deletionPresented: Binding<Bool> {
    Binding(
      get: { model.pendingDeletion != nil },
      set: { if !$0 { model.pendingDeletion = nil } }
    )
  }

  /// Focus moves off rows that are about to shift before the delete lands.
  private func confirmDeletion(_ pending: PendingSetDeletion) async {
    if keypad?.activeFocus === model {
      keypad?.focusedField = keypad?.focusedField?.keptAfterRemoving(slot: pending.index)
    }
    await model.confirmDeletion(pending)
  }

  private var openIndex: Int {
    min(model.exercise.sets.count, max(model.rowCount - 1, 0))
  }

  private var activeIndex: Int { model.editingIndex ?? openIndex }

  private var kind: SetTableKind {
    let active = tableKind(at: activeIndex)
    if case .bodyweight = active {
      let open = tableKind(at: openIndex)
      if case .load = open { return open }
    }
    return active
  }

  func kind(forRow index: Int) -> SetTableKind {
    let row = tableKind(at: index == model.editingIndex ? index : openIndex)
    if case .load = row {
      let header = kind
      if case .load = header { return header }
    }
    return row
  }

  private func tableKind(at index: Int) -> SetTableKind {
    SetTableKind.resolve(
      cardio: model.isCardio(index),
      timed: model.isTimed(index),
      loadedDistance: model.isLoadedDistance(index),
      distanceUnit: model.activeDistanceUnit(at: index),
      draft: model.draft(at: index)
    )
  }

  private var distanceUnitToggle: (() -> Void)? {
    guard kind.distanceUnit != nil else { return nil }
    let active = activeIndex
    return { model.toggleDistanceUnit(at: active) }
  }

  private var addSetButton: some View {
    Button {
      addSetTaps += 1
      withAnimation(reduceMotion ? nil : .snappy(duration: 0.25)) { model.addSet() }
    } label: {
      Label("Add set", systemImage: "plus")
        .font(DesignTokens.font(.label))
        .frame(maxWidth: .infinity, minHeight: 44)
        .background(
          RoundedRectangle(cornerRadius: 8, style: .continuous)
            .fill(DesignTokens.color(.surface2, scheme: colorScheme))
        )
        .foregroundStyle(DesignTokens.color(.ink1, scheme: colorScheme))
    }
    .buttonStyle(.syntaxPressable)
    .sensoryFeedback(.impact(weight: .light), trigger: addSetTaps)
    .padding(.top, DesignTokens.Spacing.xs)
    .accessibilityLabel("Add set")
    .accessibilityIdentifier("active-add-set")
  }
}
