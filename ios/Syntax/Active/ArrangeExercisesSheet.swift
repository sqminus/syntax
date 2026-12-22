import SwiftUI

struct ArrangeExercisesSheet: View {
  @Environment(\.dismiss) private var dismiss
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @PaletteScheme private var colorScheme
  @ObservedObject var model: ActiveWorkoutModel
  let initialOrder: [UInt32]
  let saved: ([UInt32], [UInt32]) -> Void

  @State private var order: [UInt32]
  @State private var saving = false
  @State private var failed = false

  init(model: ActiveWorkoutModel, saved: @escaping ([UInt32], [UInt32]) -> Void) {
    self.model = model
    self.saved = saved
    initialOrder = model.queuedExercises.map(\.index)
    _order = State(initialValue: initialOrder)
  }

  var body: some View {
    NavigationStack {
      List {
        ForEach(order, id: \.self) { index in
          if let exercise = model.queuedExercises.first(where: { $0.index == index }) {
            row(exercise)
              .listRowBackground(DesignTokens.color(.surface1, scheme: colorScheme))
              .accessibilityElement(children: .contain)
              .accessibilityIdentifier("arrange-row-\(index)")
          }
        }
        .onMove { source, destination in order.move(fromOffsets: source, toOffset: destination) }
      }
      .disabled(saving)
      .scrollContentBackground(.hidden)
      .syntaxScreenBackground(colorScheme)
      .environment(\.editMode, .constant(.active))
      .sensoryFeedback(.selection, trigger: order)
      .navigationTitle("Arrange exercises")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Cancel") { dismiss() }
            .accessibilityIdentifier("arrange-cancel")
            .disabled(saving)
        }
        ToolbarItem(placement: .confirmationAction) {
          Button("Done") { Task { await apply() } }
            .accessibilityIdentifier("arrange-done")
            .disabled(saving)
        }
      }
      .interactiveDismissDisabled(saving)
      .alert("Could not save order", isPresented: $failed) {
        Button("OK", role: .cancel) {}
      } message: {
        Text("Reopen Arrange to try again.")
      }
    }
    .presentationDetents([.medium, .large])
    .presentationDragIndicator(.visible)
    .presentationContentInteraction(.scrolls)
  }

  private func row(_ exercise: ExerciseRecord) -> some View {
    HStack(spacing: DesignTokens.Spacing.sm) {
      ExerciseThumbnail(exercise: ExerciseIllustration.exercise(named: exercise.name), size: 32)
        .accessibilityHidden(true)
      VStack(alignment: .leading, spacing: DesignTokens.Spacing.xs) {
        let name = SegmentName.label(for: exercise, in: model.document?.exercises ?? [])
        let badge =
          model.supersetLabel(for: exercise.index).map {
            Text("\($0) · ").foregroundStyle(DesignTokens.color(.accent, scheme: colorScheme))
          } ?? Text("")
        Text("\(badge)\(name)")
        Text("\(exercise.sets.count) / \(model.targetSetCount(for: exercise)) sets")
          .font(.caption)
          .foregroundStyle(.secondary)
      }

    }
    .accessibilityAction(named: Text("Move up")) { shift(exercise.index, by: -1) }
    .accessibilityAction(named: Text("Move down")) { shift(exercise.index, by: 1) }
  }

  private func shift(_ exercise: UInt32, by delta: Int) {
    guard let index = order.firstIndex(of: exercise), order.indices.contains(index + delta) else {
      return
    }
    withAnimation(reduceMotion ? nil : .snappy(duration: 0.25)) {
      order.swapAt(index, index + delta)
    }
  }

  @MainActor
  private func apply() async {
    guard order != initialOrder else {
      dismiss()
      return
    }
    saving = true
    defer { saving = false }
    guard await model.applyArrangement(order, replacing: initialOrder, reduceMotion: reduceMotion)
    else {
      failed = true
      return
    }
    saved(initialOrder, order)
    dismiss()
  }
}

struct CreateSupersetSheet: View {
  @PaletteScheme private var colorScheme
  @Environment(\.dismiss) private var dismiss
  @ObservedObject var model: ActiveWorkoutModel
  let anchor: UInt32
  @State private var selected: Set<UInt32> = []

  var body: some View {
    NavigationStack {
      List {
        ForEach(model.queuedExercises, id: \.index) { exercise in
          if exercise.index == anchor {
            Label(exercise.name, systemImage: "checkmark")
          } else if model.organization.superset(containing: exercise.index) == nil {
            choice(exercise)
          }
        }
      }
      .scrollContentBackground(.hidden)
      .syntaxScreenBackground(colorScheme)
      .navigationTitle("Create superset")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Cancel") { dismiss() }
        }
        ToolbarItem(placement: .confirmationAction) {
          Button("Create") {
            Task {
              await model.queue.turn.acquire()
              model.createSuperset(
                [anchor] + model.queuedExercises.map(\.index).filter { selected.contains($0) })
              await model.queue.turn.release()
              dismiss()
            }
          }
          .disabled(selected.isEmpty)
          .accessibilityIdentifier("superset-create")
        }
      }
    }
    .presentationDetents([.medium, .large])
    .presentationDragIndicator(.visible)
  }

  private func choice(_ exercise: ExerciseRecord) -> some View {
    let name = SegmentName.label(for: exercise, in: model.document?.exercises ?? [])
    let checked = selected.contains(exercise.index)
    return Button {
      if checked {
        selected.remove(exercise.index)
      } else {
        selected.insert(exercise.index)
      }
    } label: {
      HStack {
        Text(name)
        Spacer()
        Image(systemName: checked ? "checkmark.circle.fill" : "circle")
          .foregroundStyle(.tint)
          .accessibilityHidden(true)
      }
      .frame(minHeight: 44)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityAddTraits(checked ? .isSelected : [])
    .accessibilityIdentifier("superset-member-\(exercise.index)")
  }
}

struct ArrangementUndo {
  let id = UUID()
  let before: [UInt32]
  let after: [UInt32]
}

struct ArrangementUndoToast: View {
  let undo: () -> Void
  @PaletteScheme private var colorScheme

  var body: some View {
    Button(action: undo) {
      Label("Undo order", systemImage: "arrow.uturn.backward")
        .font(DesignTokens.font(.label))
        .foregroundStyle(DesignTokens.color(.ink1, scheme: colorScheme))
        .padding(.horizontal, DesignTokens.Spacing.lg)
        .frame(minHeight: 44)
        .syntaxReadoutPill(colorScheme)
    }
    .buttonStyle(.syntaxPressable)
    .padding(.bottom, DesignTokens.Spacing.sm)
    .transition(.move(edge: .bottom).combined(with: .opacity))
    .accessibilityIdentifier("arrange-undo")
  }
}
