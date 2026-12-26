import SwiftUI

struct ExerciseCard<Editor: ExerciseEditing>: View {
  @ObservedObject var model: Editor
  let exercise: ExerciseRecord
  var resting: Bool
  var catalogExercise: CatalogExercise? = nil
  var doNext: (() -> Void)? = nil
  var dissolveSuperset: (() -> Void)? = nil
  var createSuperset: (() -> Void)? = nil
  var arrange: (() -> Void)? = nil

  @PaletteScheme private var colorScheme
  @Environment(ExerciseHistoryIndex.self) private var history
  @Environment(GymKeypadState.self) private var keypad: GymKeypadState?
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.dynamicTypeSize) private var typeSize
  @Environment(\.presentExerciseSheet) private var present
  @State private var recordPulse = 0
  private var blocksEntry: Bool { model.blocksEntry }
  var body: some View {
    VStack(alignment: .leading, spacing: DesignTokens.Spacing.md) {
      header
      if !isCollapsed {
        if let target = model.setDefaults.exerciseTargets[exercise.index] {
          Text(target.text)
            .font(DesignTokens.font(.caption))
            .foregroundStyle(DesignTokens.color(.ink2, scheme: colorScheme))
            .accessibilityIdentifier("exercise-target-\(exercise.index)")
        }
        ExerciseSetRows(workout: model, exercise: exercise).disabled(blocksEntry)
      }
    }
    .syntaxCard(padding: DesignTokens.Spacing.md)
    .overlay {
      if isSelected {
        RoundedRectangle(cornerRadius: DesignTokens.radius(.card), style: .continuous)
          .strokeBorder(DesignTokens.color(.ink3, scheme: colorScheme), lineWidth: 1)
          .allowsHitTesting(false)
      }
    }
    .id(exercise.index)
    .onChange(of: exercise.sets.count) { old, new in
      guard new > old,
        PersonalRecordCheck.latestIsRecord(
          in: exercise.sets, against: history.bests(for: exercise.name))
      else { return }
      recordPulse += 1
    }
    .sensoryFeedback(.success, trigger: recordPulse)
  }

  private var isCollapsed: Bool { model.organization.collapsed.contains(exercise.index) }

  private func toggleCollapsed() {
    if !isCollapsed { keypad?.dismiss() }
    withAnimation(reduceMotion ? nil : .snappy(duration: 0.25)) {
      model.toggleCollapse(exercise.index)
    }
  }

  private var guideExercise: CatalogExercise? {
    catalogExercise ?? ExerciseIllustration.exercise(named: exercise.name)
  }

  private var isSelected: Bool { model.currentExercise?.index == exercise.index }

  private var state: FocusCardHeaderState {
    FocusCardHeaderState.make(
      exercises: model.queuedExercises,
      current: exercise,
      targetSets: model.targetSetCount(for: exercise),
      resting: resting
    )
  }

  @ViewBuilder
  private var header: some View {
    if typeSize.isAccessibilitySize {
      VStack(alignment: .leading, spacing: DesignTokens.Spacing.sm) {
        title
        HStack(spacing: DesignTokens.Spacing.sm) {
          thumbnailButton
          headerActions
        }
      }
    } else {
      HStack(spacing: DesignTokens.Spacing.sm) {
        thumbnailButton
        title
        headerActions
      }
    }
  }

  private var title: some View {
    VStack(alignment: .leading, spacing: DesignTokens.Spacing.xs) {
      exerciseName
      progress
    }
    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
    .contentShape(Rectangle())
    .onTapGesture(perform: toggleCollapsed)
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier("exercise-collapse-\(exercise.index)")
    .accessibilityLabel(isCollapsed ? "Expand \(exercise.name)" : "Collapse \(exercise.name)")
    .accessibilityAddTraits(.isButton)
    .accessibilityAction(named: Text(isCollapsed ? "Expand" : "Collapse"), toggleCollapsed)
  }

  @ViewBuilder
  private var exerciseName: some View {
    if isSelected {
      nameText
        .accessibilityIdentifier("active-current-exercise")
        .accessibilityAddTraits(.isHeader)
    } else {
      Button {
        keypad?.dismiss()
        model.showExercise(exercise.index)
      } label: {
        nameText
      }
      .buttonStyle(.plain)
      .disabled(blocksEntry)
      .accessibilityHint("Shows this exercise's set entry")
      .accessibilityIdentifier("exercise-card-\(exercise.index)")
    }
  }

  @ViewBuilder
  private var headerActions: some View {
    LiveRecordBadge(exercise: exercise, pulse: recordPulse)
    Spacer(minLength: 0)
    ExerciseCardMenu(
      model: model, exercise: exercise, doNext: doNext, dissolveSuperset: dissolveSuperset,
      createSuperset: createSuperset,
      arrange: arrange, catalogExercise: guideExercise
    )
    .disabled(blocksEntry)
  }

  private var thumbnailButton: some View {
    Button {
      present?(.guide(name: exercise.name, history: history, exercise: guideExercise))
    } label: {
      ExerciseThumbnail(exercise: guideExercise, size: 36)
        .frame(minWidth: 44, minHeight: 44)
        .contentShape(Rectangle())
    }
    .buttonStyle(.syntaxPressable)
    .accessibilityLabel("Form guide for \(exercise.name)")
    .accessibilityHint("Shows how to do this exercise")
    .accessibilityIdentifier("exercise-guide-open-\(exercise.index)")
  }

  private var nameText: some View {
    let name = SegmentName.label(for: exercise, in: model.document?.exercises ?? [])
    let badge =
      model.supersetLabel(for: exercise.index).map {
        Text("\($0) · ").foregroundStyle(DesignTokens.color(.accent, scheme: colorScheme))
      } ?? Text("")
    return Text("\(badge)\(name)")
      .font(DesignTokens.font(.cardTitle))
      .foregroundStyle(DesignTokens.color(.ink1, scheme: colorScheme))
      .multilineTextAlignment(.leading)
  }

  @ViewBuilder
  private var progress: some View {
    let text = Text(state.sets)
      .accessibilityLabel("\(state.completed) of \(state.total) sets")
      .font(DesignTokens.font(.caption).monospacedDigit())
      .foregroundStyle(DesignTokens.color(progressTone, scheme: colorScheme))
      .lineLimit(1)
      .fixedSize(horizontal: true, vertical: false)
    if isSelected {
      text.accessibilityIdentifier("focus-set-progress")
    } else {
      text
    }
  }

  private var progressTone: DesignTokens.ColorName {
    state.total > 0 && state.completed >= state.total ? .green : .ink2
  }
}
