import SwiftUI

struct ActiveWorkoutView: View {
  @ObservedObject var model: ActiveWorkoutModel
  var existingPath: String?
  let discard: @MainActor (WorkoutDiscardScope) async -> Void

  @PaletteScheme private var colorScheme
  @Environment(\.workoutVault) private var vault
  @State private var didPrepare = false
  @State private var showsSessionNote = false

  var body: some View {
    Group {
      if showsSession {
        SessionLoggingView(
          model: model, heading: heading, showsSessionNote: $showsSessionNote, close: close)
      } else {
        startScreen
      }
    }
    .modifier(WorkoutActions(model: model, showsSessionNote: $showsSessionNote, discard: discard))
    .task {
      guard !didPrepare else { return }
      didPrepare = true
      // A workout started from Train is already open; a resumed path must not replace it.
      guard !model.hasWorkout else { return }
      if let existingPath {
        await model.load(relativePath: existingPath)
      } else {
        await startEmpty()
      }
    }
  }

  private func close() {
    Task { await discard(.emptyOnly) }
  }

  private var startScreen: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 16) {
        Text(heading)
          .font(DesignTokens.font(.largeTitle))
          .foregroundStyle(DesignTokens.color(.ink1, scheme: colorScheme))
          .accessibilityIdentifier("active-title")
          .accessibilityAddTraits(.isHeader)
          .frame(maxWidth: .infinity, alignment: .leading)
        if model.acknowledgement != .idle {
          EditStatusView(
            acknowledgement: model.acknowledgement,
            reload: { Task { await model.reload() } },
            retry: { Task { await model.retry() } },
            discard: { Task { await model.finishReview() } },
            showsDismiss: false
          )
        }
        if model.acknowledgement == .idle {
          ProgressView()
            .frame(maxWidth: .infinity)
            .accessibilityIdentifier("active-starting")
        } else {
          Button(TrainCopy.startWorkout) { Task { await startEmpty() } }
            .buttonStyle(.syntaxPrimary(fullWidth: true))
            .accessibilityIdentifier("active-start-retry")
        }
      }
      .frame(maxWidth: 680, alignment: .leading)
      .frame(maxWidth: .infinity)
      .padding(.horizontal, 20)
      .padding(.top, 8)
      .padding(.bottom, 24)
    }
    .syntaxScreenBackground(colorScheme)
    .toolbar(.visible, for: .navigationBar)
    .toolbar {
      ToolbarItem(placement: .topBarLeading) { WorkoutExitButton(close: close) }
    }
    .navigationTitle(ActiveCopy.screenTitle)
    .navigationBarTitleDisplayMode(.inline)
  }

  private var heading: String {
    if let title = model.document?.heading?.title, !title.isEmpty {
      return title
    }
    if let date = model.document?.heading?.date, !date.isEmpty {
      return date
    }
    return ActiveCopy.screenTitle
  }

  private var showsSession: Bool {
    model.hasWorkout || existingPath != nil
  }

  private func startEmpty() async {
    guard vault != nil else { return }
    await WorkoutStarter().begin(
      title: RoutineGenerator.freestyleTitle, exerciseNames: [], model: model)
  }
}
