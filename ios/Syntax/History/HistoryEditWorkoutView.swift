import SwiftUI

/// Edits a saved workout in place. The model runs in saved-workout mode, so this
/// screen has no clock, rest timer, Finish or Discard, and never touches the live session.
struct HistoryEditWorkoutView: View {
  @StateObject private var model: ActiveWorkoutModel
  let relativePath: String
  private let changed: () -> Void
  let done: () -> Void

  @PaletteScheme private var colorScheme
  // Empty on purpose: the file being edited would otherwise show as its own previous session.
  @State private var history = ExerciseHistoryIndex()
  @State private var didLoad = false
  @State private var isLoading = true
  @State private var sheet: Sheet?
  @State private var query = ""
  @State private var showsRename = false
  @State private var renameText = ""
  @State private var keypad = GymKeypadState()

  /// One sheet slot for the screen and its cards, so presentations never race.
  private enum Sheet: Identifiable {
    case adder
    case metadata
    case card(ExerciseCardSheet)
    case plates(SetPlateRequest)

    var id: String {
      switch self {
      case .adder: "adder"
      case .metadata: "metadata"
      case .card(let card): "card-\(card.id)"
      case .plates(let request): "plates-\(request.id)"
      }
    }
  }

  init(
    makeModel: @escaping @MainActor () -> ActiveWorkoutModel, relativePath: String,
    changed: @escaping () -> Void = {}, done: @escaping () -> Void
  ) {
    _model = StateObject(wrappedValue: makeModel())
    self.relativePath = relativePath
    self.changed = changed
    self.done = done
  }

  var body: some View {
    exerciseScroll
      .syntaxScreenBackground(colorScheme)
      .navigationTitle(HistoryEditCopy.editWorkout)
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .topBarTrailing) {
          Button(HistoryEditCopy.done) {
            keypad.dismiss()
            done()
          }
          .font(DesignTokens.font(.label))
          .foregroundStyle(DesignTokens.color(.ink1, scheme: colorScheme))
          .tint(DesignTokens.color(.ink1, scheme: colorScheme))
          .disabled(isSaving)
          .accessibilityIdentifier("history-edit-done")
        }
      }
      .environment(\.presentExerciseSheet) { present(.card($0)) }
      .sheet(item: $sheet) { sheetContent($0) }
      .onChange(of: keypad.plateRequest?.id) { _, _ in
        guard let request = keypad.plateRequest else { return }
        keypad.plateRequest = nil
        present(.plates(request))
      }
      .modifier(
        WorkoutRenamePrompt(isPresented: $showsRename, text: $renameText) { title in
          Task { await model.renameWorkout(to: title) }
        }
      )
      .onChange(of: model.readDigest) { previous, current in
        if previous != nil, current != nil { changed() }
      }
      .environment(history)
      .environment(keypad)
      .modifier(SnapshotAppearMarker(screen: .historyEdit))
      .task { await load() }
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
      .safeAreaInset(edge: .bottom, spacing: 0) { bottomKeypad }
      .modifier(GymKeypadScroll(keypad: keypad, proxy: proxy))
    }
  }

  private var bottomKeypad: some View {
    VStack(spacing: 0) {
      if keypad.isVisible {
        GymNumericKeypad(keypad: keypad)
          .transition(.move(edge: .bottom).combined(with: .opacity))
      }
    }
    .animation(.snappy, value: keypad.isVisible)
  }

  @ViewBuilder
  private func sheetContent(_ shown: Sheet) -> some View {
    switch shown {
    case .adder:
      AddExerciseSheet(query: $query) { names in
        sheet = nil
        query = ""
        Task { await append(names) }
      }
    case .metadata:
      WorkoutMetadataSheet(model: model, fileName: (relativePath as NSString).lastPathComponent)
    case .card(let card):
      ExerciseCardSheetView(sheet: card, model: model) { sheet = nil }
    case .plates(let request):
      PlateCalculatorSheet(initialWeight: request.weight, unit: request.unit, apply: request.apply)
    }
  }

  private func load() async {
    guard !didLoad else { return }
    didLoad = true
    isLoading = true
    await model.load(relativePath: relativePath)
    isLoading = false
  }

  private var content: some View {
    VStack(alignment: .leading, spacing: DesignTokens.Spacing.md) {
      titleButton
      if model.document != nil { workoutHeaderActions }
      if let reasons = model.readOnlyReasons {
        ReadOnlyWorkoutNotice(reasons: reasons)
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
      if model.document == nil {
        if isLoading {
          ProgressView()
            .frame(maxWidth: .infinity)
            .accessibilityIdentifier("history-edit-loading")
        } else if !showsEditStatus {
          VStack(alignment: .leading, spacing: DesignTokens.Spacing.sm) {
            Text("Could not open this workout.")
              .font(DesignTokens.font(.body))
              .foregroundStyle(DesignTokens.color(.ink2, scheme: colorScheme))
            Button("Try again") {
              Task {
                isLoading = true
                await model.load(relativePath: relativePath)
                isLoading = false
              }
            }
            .buttonStyle(.syntaxSecondary(fullWidth: true))
          }
          .syntaxCard(padding: DesignTokens.Spacing.md)
        }
      } else {
        exerciseCards
          .disabled(model.readOnlyReasons != nil)
      }
    }
  }

  private var workoutHeaderActions: some View {
    VStack(alignment: .leading, spacing: DesignTokens.Spacing.sm) {
      Button("Edit date and duration", systemImage: "calendar") { present(.metadata) }
        .buttonStyle(.syntaxSecondary(fullWidth: false))
        .disabled(!model.canEditWorkoutHeader || isSaving)
        .accessibilityIdentifier("history-edit-metadata")
      SessionNoteControl(
        note: model.sessionNote, canEdit: model.canEditWorkoutHeader && !isSaving,
        id: "history-edit-session-note"
      ) { await model.updateWorkoutHeader(.note($0)) }
    }
  }

  private var titleButton: some View {
    Button(action: beginRename) {
      HStack(alignment: .firstTextBaseline, spacing: DesignTokens.Spacing.sm) {
        Text(heading)
          .font(DesignTokens.font(.title))
          .foregroundStyle(DesignTokens.color(.ink1, scheme: colorScheme))
          .multilineTextAlignment(.leading)
        Image(systemName: "pencil")
          .foregroundStyle(DesignTokens.color(.ink3, scheme: colorScheme))
          .accessibilityHidden(true)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
    .buttonStyle(.plain)
    .disabled(!canRename)
    .accessibilityHint(canRename ? HistoryEditCopy.renameHint : "")
    .accessibilityAddTraits(.isHeader)
    .accessibilityIdentifier("history-edit-title")
  }

  @ViewBuilder
  private var exerciseCards: some View {
    ForEach(model.queuedExercises, id: \.index) { exercise in
      ExerciseCard(model: model, exercise: exercise, resting: false)
    }
    Button {
      present(.adder)
    } label: {
      Label("Add exercise", systemImage: "plus")
    }
    .buttonStyle(.syntaxPrimary(fullWidth: true))
    .accessibilityIdentifier("add-exercise")
  }

  private var heading: String {
    let parsed = model.document?.heading
    if let title = parsed?.title, !title.isEmpty { return title }
    if let date = parsed?.date, !date.isEmpty { return date }
    return HistoryEditCopy.editWorkout
  }

  private var canRename: Bool {
    model.document != nil && model.readOnlyReasons == nil
  }

  private var isSaving: Bool {
    if case .pending = model.acknowledgement { return true }
    return false
  }

  private var showsEditStatus: Bool {
    switch model.acknowledgement {
    case .idle, .pending, .saved: false
    case .conflict, .needsReview, .failed: true
    }
  }

  private func beginRename() {
    keypad.dismiss()
    renameText = heading
    showsRename = true
  }

  private func present(_ next: Sheet) {
    keypad.dismiss()
    sheet = next
  }

  private func append(_ names: [String]) async {
    guard let first = await model.appendExercises(names) else { return }
    model.selectExercise(first)
  }
}
