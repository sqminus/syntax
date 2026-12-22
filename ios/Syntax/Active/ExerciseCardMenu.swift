import SwiftUI

/// Card-level actions for logging, order, and exercise changes.
struct ExerciseCardMenu: View {
  @ObservedObject var model: ActiveWorkoutModel
  let exercise: ExerciseRecord
  var doNext: (() -> Void)? = nil
  var createSuperset: (() -> Void)? = nil
  var arrange: (() -> Void)? = nil
  var catalogExercise: CatalogExercise? = nil

  @PaletteScheme private var colorScheme
  @Environment(\.workoutVault) private var vault
  @Environment(\.presentExerciseSheet) private var present
  @Environment(ExerciseHistoryIndex.self) private var history
  @Environment(GymKeypadState.self) private var keypad: GymKeypadState?
  @State private var pendingChange: PendingChange?

  private struct PendingChange {
    let action: Change
    let name: String
    let exercise: ExerciseRecord
  }

  private enum Change: String {
    case replace = "Replace"
    case remove = "Remove"
  }

  var body: some View {
    Menu {
      Button {
        model.requestAddSet(for: exercise.index)
      } label: {
        Label(ActiveCopy.addSet, systemImage: "plus")
      }
      .accessibilityIdentifier("exercise-add-set-\(exercise.index)")
      loggingModeMenu
      if PlateCalculatorSeed.isBarbellLoad(exercise) {
        Button {
          let seed = plateSeed
          afterMenuCloses { present?(.plates(weight: seed.weight, unit: seed.unit)) }
        } label: {
          Label("Plate calculator", systemImage: "scalemass")
        }
        .accessibilityIdentifier("exercise-plates-\(exercise.index)")
      }
      recordsButton
      if !model.isEditingSavedWorkout {
        sessionActions
        if let arrange {
          Button {
            afterMenuCloses(arrange)
          } label: {
            Label("Arrange exercises…", systemImage: "arrow.up.arrow.down")
          }
          .accessibilityIdentifier("exercise-arrange-\(exercise.index)")
        }
      }
      headingActions
    } label: {
      Image(systemName: "ellipsis")
        .font(.body.weight(.semibold))
        .foregroundStyle(DesignTokens.color(.ink2, scheme: colorScheme))
        .frame(width: 32, height: 28)
        .background(Capsule().fill(DesignTokens.color(.surface2, scheme: colorScheme)))
        .frame(minWidth: 44, minHeight: 44)
        .contentShape(Rectangle())
    }
    .accessibilityLabel("More for \(name)")
    .accessibilityIdentifier("exercise-menu-\(exercise.index)")
    .alert(
      pendingChange.map { "\($0.action.rawValue) \($0.name)?" } ?? "",
      isPresented: Binding(get: { pendingChange != nil }, set: { if !$0 { pendingChange = nil } }),
      presenting: pendingChange
    ) { change in
      Button(change.action.rawValue, role: .destructive) {
        ModalHandoff.afterAlert { perform(change.action, on: change.exercise) }
      }
      Button("Cancel", role: .cancel) {}
    } message: { change in
      Text(changeMessage(change))
    }
  }

  private var plateSeed: (weight: Double?, unit: WeightUnit) {
    if model.draft.exerciseIndex == exercise.index, !model.draft.bodyweight,
      let weight = PlateCalculator.parse(model.draft.weight), weight > 0
    {
      let unit: WeightUnit = model.draft.unit == .lbs ? .pounds : .kilograms
      return (weight: weight, unit: unit)
    }
    return PlateCalculatorSeed.make(for: exercise)
  }

  private var name: String {
    SegmentName.label(for: exercise, in: model.document?.exercises ?? [])
  }

  private var recordsButton: some View {
    Button {
      let sheet = ExerciseCardSheet.records(
        name: exercise.name, history: history, exercise: catalogExercise)
      afterMenuCloses { present?(sheet) }
    } label: {
      Label("Exercise & PRs", systemImage: "trophy")
    }
    .accessibilityIdentifier("exercise-records-\(exercise.index)")
  }

  private var loggingModeMenu: some View {
    let current = model.loggingMode(for: exercise)
    return Menu {
      ForEach(ExerciseLoggingMode.allCases, id: \.self) { mode in
        Button {
          model.setLoggingMode(mode, for: exercise.index)
        } label: {
          if mode == current {
            Label(mode.label, systemImage: "checkmark")
          } else {
            Label(mode.label, systemImage: mode.symbol)
          }
        }
        .accessibilityIdentifier("exercise-mode-\(mode.rawValue)-\(exercise.index)")
      }
    } label: {
      Label("Logging mode", systemImage: "slider.horizontal.3")
    }
    .accessibilityIdentifier("exercise-logging-mode-\(exercise.index)")
  }

  @ViewBuilder
  private var sessionActions: some View {
    if let doNext {
      Button(action: doNext) {
        Label("Do next", systemImage: "arrow.right")
      }
      .accessibilityIdentifier("exercise-do-next-\(exercise.index)")
    }
    if model.organization.superset(containing: exercise.index) != nil {
      Button {
        model.removeSuperset(containing: exercise.index)
      } label: {
        Label("Dissolve superset", systemImage: "link.badge.minus")
      }
    } else if let createSuperset {
      Button(action: createSuperset) {
        Label("Create superset", systemImage: "link")
      }
      .accessibilityIdentifier("exercise-create-superset-\(exercise.index)")
    }
  }

  @ViewBuilder
  private var headingActions: some View {
    Button {
      request(.replace)
    } label: {
      Label("Replace exercise", systemImage: "arrow.left.arrow.right")
    }
    .accessibilityIdentifier("exercise-replace-\(exercise.index)")
    Button(role: .destructive) {
      request(.remove)
    } label: {
      Label("Remove exercise", systemImage: "trash")
    }
    .accessibilityIdentifier("exercise-remove-\(exercise.index)")
  }

  private func afterMenuCloses(_ action: @escaping @MainActor () -> Void) {
    keypad?.dismiss()
    ModalHandoff.afterMenu(action)
  }

  private func request(_ change: Change) {
    let source = exercise
    let pending = PendingChange(action: change, name: name, exercise: source)
    afterMenuCloses {
      if source.sets.isEmpty {
        perform(change, on: source)
      } else {
        pendingChange = pending
      }
    }
  }

  private func perform(_ change: Change, on source: ExerciseRecord) {
    switch change {
    case .replace:
      present?(.replace(source))
    case .remove:
      Task { await model.removeExercise(source, vault: vault) }
    }
  }

  private func changeMessage(_ change: PendingChange) -> String {
    let sets = HistoryListCopy.count(
      change.exercise.sets.count, one: "logged set", many: "logged sets")
    let verb = change.action == .replace ? "removed" : "deleted"
    return "\(sets) will be \(verb)."
  }
}
