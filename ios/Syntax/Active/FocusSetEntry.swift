import SwiftUI
import UIKit

/// Editable value cells for the open row, or for a logged row being corrected.
struct FocusSetEntry: View {
  @Bindable var model: ExerciseFocusModel
  var index: Int
  var kind: SetTableKind
  @Environment(GymKeypadState.self) private var keypad: GymKeypadState?
  @Environment(\.startSetTimer) private var startSetTimer
  @Environment(\.workoutVault) private var vault
  @PaletteScheme private var colorScheme
  private let metrics = SetTableMetrics()

  var body: some View {
    fields
      .task { await reloadExerciseKind() }
      .modifier(SnapshotActiveEntry(model: model, index: index, kind: kind))
  }

  @ViewBuilder
  private var fields: some View {
    switch kind {
    case .loadedDistance(_, let dist):
      column(0) { loadField }
      column(1) { distanceField(unit: dist) }
      column(2) { timeField(placeholder: "opt") }
    case .cardio(let dist):
      column(0) { distanceField(unit: dist) }
      column(1) { timeField(placeholder: "0:00") }
    case .timed:
      column(0) { timedFields }
    case .bodyweight:
      column(0) { repsField }
    case .load:
      column(0) { weightField }
      column(1) { repsField }
    }
  }

  private func column<Content: View>(
    _ position: Int, @ViewBuilder content: () -> Content
  ) -> some View {
    SetValueColumn(
      title: kind.valueHeaders[position], stacked: metrics.stacksValues, content: content
    )
    .frame(width: kind == .timed ? metrics.timedWidth : nil)
    .frame(maxWidth: kind == .timed ? nil : .infinity)
  }

  private var timedFields: some View {
    HStack(spacing: DesignTokens.Spacing.xs) {
      timeField(placeholder: "0:00")
      if let startSetTimer, model.state(at: index) == .current {
        Button {
          startSetTimer(model, index)
        } label: {
          Image(systemName: "play.fill")
            .font(.body.weight(.semibold))
            .foregroundStyle(DesignTokens.color(.accent, scheme: colorScheme))
            .frame(width: 44, height: 44)
            .background(
              DesignTokens.color(.surface2, scheme: colorScheme),
              in: RoundedRectangle(cornerRadius: 10, style: .continuous)
            )
        }
        .buttonStyle(.syntaxPressable)
        .accessibilityLabel("Start timer for set \(model.workingSetNumber(at: index))")
        .accessibilityIdentifier("active-set-timer-play")
      } else if !metrics.stacksValues {
        Color.clear.frame(width: 44, height: 1)
      }
    }
  }

  private func distanceField(unit: DistanceUnit) -> some View {
    numericField(
      placeholder: unit.rawValue,
      text: binding(\.distance),
      field: .distance(index),
      label: "Distance for set \(model.workingSetNumber(at: index))",
      id: "focus-distance"
    )
  }

  private func timeField(placeholder: String) -> some View {
    numericField(
      placeholder: placeholder,
      text: binding(\.duration),
      field: .duration(index),
      label: "Time for set \(model.workingSetNumber(at: index))",
      id: "focus-time"
    )
  }

  private var loadField: some View {
    numericField(
      placeholder: "—",
      text: binding(\.load),
      field: .load(index),
      label: "Weight for set \(model.workingSetNumber(at: index))",
      id: "active-weight"
    )
    .tactileScrub(
      enabled: TactileScrubber.applies(to: kind, field: .load(index), bodyweight: false),
      field: .load(model.draft(at: index).unit),
      text: binding(\.load)
    )
  }

  @ViewBuilder
  private var weightField: some View {
    if model.draft(at: index).bodyweight {
      SetValueText(text: "BW", width: nil)
        .frame(maxWidth: .infinity, minHeight: 44)
    } else {
      let unit = model.draft(at: index).unit
      HStack(spacing: DesignTokens.Spacing.xs) {
        numericField(
          placeholder: "—",
          text: binding(\.weight),
          field: .weight(index),
          label: "Weight for set \(model.workingSetNumber(at: index))",
          id: "active-weight"
        )
        .tactileScrub(
          enabled: TactileScrubber.applies(
            to: kind, field: .weight(index), bodyweight: model.draft(at: index).bodyweight),
          field: .weight(model.draft(at: index).unit),
          text: binding(\.weight)
        )
        if case .load(let headerUnit) = kind, unit != headerUnit {
          Text(unit == .lbs ? "lb" : "kg")
            .font(DesignTokens.font(.caption))
            .foregroundStyle(DesignTokens.color(.ink2, scheme: colorScheme))
        }
      }
    }
  }

  private var repsField: some View {
    numericField(
      placeholder: "—",
      text: binding(\.reps),
      field: .reps(index),
      label: "Reps for set \(model.workingSetNumber(at: index))",
      id: "active-reps"
    )
    .tactileScrub(
      enabled: TactileScrubber.applies(
        to: kind, field: .reps(index), bodyweight: model.draft(at: index).bodyweight),
      field: .reps,
      text: binding(\.reps)
    )
  }

  private func numericField(
    placeholder: String,
    text: Binding<String>,
    field: FocusField,
    label: String,
    id: String
  ) -> some View {
    let focused = isFocused(field)
    return GymNumericTextField(
      placeholder: placeholder,
      text: text,
      isFocused: focused,
      accessibilityLabel: label,
      accessibilityIdentifier: id,
      inkColor: UIColor(DesignTokens.color(.ink1, scheme: colorScheme)),
      placeholderColor: UIColor(DesignTokens.color(.ink3, scheme: colorScheme)),
      onFocus: { keypad?.focus(field, in: model) },
      onBlur: {
        if isFocused(field) {
          keypad?.focusedField = nil
        }
      }
    )
    .modifier(SetValueFieldStyle(width: nil, focused: focused))
  }

  private func isFocused(_ field: FocusField) -> Bool {
    keypad?.activeFocus === model && keypad?.focusedField == field
  }

  private func reloadExerciseKind() async {
    model.applyExerciseKind()
    let loaded = await CustomExerciseStore.load(from: vault)
    guard !Task.isCancelled else { return }
    FocusExerciseKind.customCatalog = loaded
    model.applyExerciseKind(custom: loaded)
  }

  private func binding(_ key: WritableKeyPath<SetEntryDraft, String>) -> Binding<String> {
    Binding(
      get: { model.draft(at: index)[keyPath: key] },
      set: { value in model.updateDraft(at: index) { $0[keyPath: key] = value } }
    )
  }
}

/// Set actions behind the SET badge, kept off the row so each row stays compact.
struct FocusSetRowMenu: View {
  @Bindable var model: ExerciseFocusModel
  var index: Int
  var kind: SetTableKind
  var policy: FocusSetMenuPolicy
  /// Called after a planned row goes, so the table can drop focus from shifted rows.
  var removed: (Int) -> Void = { _ in }

  @Environment(GymKeypadState.self) private var keypad: GymKeypadState?

  var body: some View {
    let number = model.workingSetNumber(at: index)
    let warmup = model.draft(at: index).warmup
    Button {
      Task { await model.toggleWarmup(at: index) }
    } label: {
      Label(warmup ? "Mark as working set" : "Mark as warm-up", systemImage: "flame")
    }
    Button {
      presentAfterMenu { model.noteTarget = FocusSetSlot(index: index) }
    } label: {
      Label(
        model.annotation(at: index).isEmpty ? "Add note / RPE" : "Edit note / RPE",
        systemImage: "note.text")
    }
    .accessibilityIdentifier("focus-set-note-rpe")
    if !model.isCardio(index) && !model.isTimed(index) {
      let current = model.draft(at: index)
      Button {
        Task { await model.toggleBodyweight(at: index) }
      } label: {
        Label(
          current.bodyweight ? "Add weight" : "Use bodyweight",
          systemImage: current.bodyweight ? "scalemass" : "figure.strengthtraining.traditional")
      }
      if !current.bodyweight {
        Button {
          Task { await model.toggleUnit(at: index) }
        } label: {
          Label(
            current.unit == .kg ? "Switch to lbs" : "Switch to kg",
            systemImage: "arrow.left.arrow.right")
        }
      }
    }
    switch model.state(at: index) {
    case .current: currentActions(number)
    case .completed: completedActions(number)
    case .notStarted: upcomingActions(number)
    }
  }

  private func presentAfterMenu(_ action: @escaping @MainActor () -> Void) {
    keypad?.dismiss()
    ModalHandoff.afterMenu(action)
  }

  @ViewBuilder
  private func currentActions(_ number: Int) -> some View {
    if model.previousAvailable(at: index) {
      Button {
        model.fillFromPrevious(at: index)
      } label: {
        Label("Use previous values", systemImage: "arrow.uturn.backward")
      }
    }
    Button {
      model.clearDraft(at: index)
    } label: {
      Label("Clear set \(number)", systemImage: "eraser")
    }
    .accessibilityIdentifier("active-clear-set")
    Button {
      model.skipCurrent()
    } label: {
      Label("Skip set \(number)", systemImage: "forward")
    }
    .accessibilityIdentifier("active-skip-set")
  }

  @ViewBuilder
  private func upcomingActions(_ number: Int) -> some View {
    if policy.removal == .removeUpcoming {
      Button(role: .destructive) {
        model.removeUpcoming(at: index)
        removed(index)
      } label: {
        Label("Remove set \(number)", systemImage: "minus")
      }
      .accessibilityIdentifier("focus-remove-set")
    }
  }

  @ViewBuilder
  private func completedActions(_ number: Int) -> some View {
    if model.editingIndex == index {
      Button {
        model.cancelEdit()
        keypad?.dismiss()
      } label: {
        Label("Cancel editing set \(number)", systemImage: "xmark")
      }
    } else {
      Button {
        model.beginEdit(at: index)
        let field = kind.field(
          inColumn: 0, row: index, bodyweight: model.draft(at: index).bodyweight)
        keypad?.focus(field, in: model)
      } label: {
        Label("Edit set \(number)", systemImage: "pencil")
      }
    }
    if policy.removal == .deleteLogged {
      Button(role: .destructive) {
        presentAfterMenu { model.askToDelete(at: index) }
      } label: {
        Label("Delete set \(number)", systemImage: "trash")
      }
      .accessibilityIdentifier("focus-delete-set")
    }
  }
}

extension SetTableKind {
  func field(inColumn column: Int, row: Int, bodyweight: Bool) -> FocusField {
    switch self {
    case .load: column == 0 && !bodyweight ? .weight(row) : .reps(row)
    case .bodyweight: .reps(row)
    case .timed: .duration(row)
    case .cardio: column == 0 ? .distance(row) : .duration(row)
    case .loadedDistance:
      switch column {
      case 0: .load(row)
      case 1: .distance(row)
      default: .duration(row)
      }
    }
  }
}

enum FocusKeyboardStep {
  static func amount(_ unit: MassUnitSpec) -> Double {
    unit == .kg ? 2.5 : 5
  }

  static func weight(_ unit: MassUnitSpec) -> String {
    SetEntryDraft.display(amount(unit))
  }

  static func distanceAmount(_ unit: DistanceUnit) -> Double {
    unit == .m ? 5 : 0.5
  }

  static func distance(_ unit: DistanceUnit) -> String {
    let value = distanceAmount(unit)
    return "\(SetEntryDraft.display(value))\(unit.rawValue)"
  }
}
