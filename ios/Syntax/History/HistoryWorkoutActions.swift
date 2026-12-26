import SwiftUI

enum HistoryWorkoutCopy {
  static let actions = String(localized: "Workout actions")
  static let repeatWorkout = String(localized: "Repeat workout")
  static let saveRoutine = String(localized: "Save as routine")
}

extension HistoryWorkout {
  var repeatPlan: RepeatLastPlan? { RepeatLastPlan.make(self) }

  var routineExerciseNames: [String] {
    let names = parsed?.exercises.map { $0.name.trimmingCharacters(in: .whitespacesAndNewlines) }
    return (names ?? []).filter { !$0.isEmpty }
  }

  var routineExercises: [NextWorkoutExercise] {
    (parsed?.exercises.map(NextWorkoutExercise.init(logged:)) ?? []).filter { !$0.name.isEmpty }
  }
}

/// Set by `HistoryListView` so every pushed History screen can repeat or save a workout.
struct HistoryWorkoutActions {
  let sessionID: Int
  let workout: @MainActor (String) -> HistoryWorkout?
  let progression: @MainActor (String) -> [ExerciseProgressionPoint]
  var repeatWorkout: (@MainActor (RepeatLastPlan) -> Void)?
  var startScheduled: (@MainActor (ScheduledSession) -> Void)?
  let saveRoutine: @MainActor (RoutineSaveRequest) async -> RoutineSaveOutcome
  var makeEditor: (@MainActor () -> SavedWorkoutEditor)?
  var reload: @MainActor (String?) async -> Void = { _ in }
  var exerciseHistory: (@MainActor (_ name: String, _ fileName: String) -> [LibrarySessionEntry])?
  var priorBests: (@MainActor (String) -> [String: ExerciseBests])?
}

private struct HistoryWorkoutActionsKey: EnvironmentKey {
  static let defaultValue: HistoryWorkoutActions? = nil
}

extension EnvironmentValues {
  var historyWorkoutActions: HistoryWorkoutActions? {
    get { self[HistoryWorkoutActionsKey.self] }
    set { self[HistoryWorkoutActionsKey.self] = newValue }
  }
}

struct HistoryRoutineRequest: Equatable {
  var fileName: String
  var title: String
}

/// Actions shared by the workout row and detail menus.
struct HistoryWorkoutMenuItems: View {
  let fileName: String
  let title: String
  @Binding var routineRequest: HistoryRoutineRequest?
  @Binding var editRequest: HistoryEditRequest?
  @Binding var pendingDelete: String?

  @Environment(\.historyWorkoutActions) private var actions
  @Environment(\.historyDelete) private var deleteAction

  var body: some View {
    let workout = actions?.workout(fileName)
    let available = HistoryDetailAvailability.make(
      workout: workout, repeats: actions?.repeatWorkout != nil, edits: actions?.makeEditor != nil,
      deletes: deleteAction != nil)

    if available.canEdit {
      Button(HistoryEditCopy.editWorkout, systemImage: "pencil") {
        ModalHandoff.afterMenu { editRequest = HistoryEditRequest(fileName: fileName) }
      }
      .accessibilityIdentifier("history-edit-workout")
    }
    if let repeatWorkout = actions?.repeatWorkout, let plan = workout?.repeatPlan {
      Button(HistoryWorkoutCopy.repeatWorkout, systemImage: "arrow.counterclockwise") {
        ModalHandoff.afterMenu { repeatWorkout(plan) }
      }
      .accessibilityIdentifier("history-repeat-workout")
    }
    if available.canSaveRoutine {
      Button(HistoryWorkoutCopy.saveRoutine, systemImage: "square.and.arrow.down") {
        ModalHandoff.afterMenu {
          routineRequest = HistoryRoutineRequest(fileName: fileName, title: title)
        }
      }
      .accessibilityIdentifier("history-save-routine")
    }
    if available.canDelete {
      Section {
        Button(HistoryDeleteCopy.action, systemImage: "trash", role: .destructive) {
          ModalHandoff.afterMenu { pendingDelete = fileName }
        }
        .accessibilityIdentifier("history-delete-workout")
      }
    }
  }
}

/// Asks for a routine name, saves it, and reports the result.
struct HistoryRoutineFlow: ViewModifier {
  @Binding var request: HistoryRoutineRequest?

  @Environment(\.historyWorkoutActions) private var actions
  @State private var name = ""
  @State private var outcome: RoutineSaveOutcome?

  func body(content: Content) -> some View {
    content
      .onChange(of: request) { _, new in
        if let new { name = new.title }
      }
      .alert(RoutineSaveCopy.title, isPresented: isAsking, presenting: request) { pending in
        TextField(RoutineSaveCopy.nameField, text: $name)
        Button(RoutineSaveCopy.save) { Task { await save(pending) } }
        Button(RoutineSaveCopy.cancel, role: .cancel) {}
      }
      .modifier(RoutineSaveResultAlert(outcome: $outcome) { await save(.replace($0)) })
  }

  private var isAsking: Binding<Bool> {
    Binding(get: { request != nil }, set: { if !$0 { request = nil } })
  }

  private func save(_ pending: HistoryRoutineRequest) async {
    request = nil
    let exercises = actions?.workout(pending.fileName)?.routineExercises ?? []
    await save(.create(name: name, exercises: exercises))
  }

  private func save(_ request: RoutineSaveRequest) async {
    let result = await actions?.saveRoutine(request) ?? .failed(RoutineSaveCopy.failed)
    await ModalHandoff.waitForAlertDismissal()
    outcome = result
  }
}

extension View {
  func historyRoutineFlow(request: Binding<HistoryRoutineRequest?>) -> some View {
    modifier(HistoryRoutineFlow(request: request))
  }
}

@MainActor
extension HistoryScreenModel {
  func workoutActions(
    vault: VaultStore?, repeatWorkout: ((RepeatLastPlan) -> Void)?,
    startScheduled: ((ScheduledSession) -> Void)? = nil,
    routineSaved: @escaping () -> Void, makeEditor: (@MainActor () -> SavedWorkoutEditor)?,
    customExercises: [CatalogExercise] = []
  ) -> HistoryWorkoutActions {
    let session = index.sessionID
    return HistoryWorkoutActions(
      sessionID: session,
      workout: { [self] fileName in
        guard session == index.sessionID else { return nil }
        return workouts[fileName]
      },
      progression: { [self] name in
        guard session == index.sessionID else { return [] }
        return progressionPoints(name, customExercises: customExercises)
      },
      repeatWorkout: repeatWorkout,
      startScheduled: startScheduled,
      saveRoutine: { [self] request in
        guard session == index.sessionID else { return .failed(RoutineSaveCopy.failed) }
        let outcome = await RoutineSave.perform(request, vault: vault)
        if case .saved = outcome { routineSaved() }
        return outcome
      },
      makeEditor: makeEditor,
      reload: { [self] fileName in
        guard session == index.sessionID else { return }
        if let fileName {
          await index.changed(fileName, session: session)
        } else {
          await index.refresh()
        }
      },
      exerciseHistory: { [self] name, fileName in
        guard session == index.sessionID else { return [] }
        let recent = snapshot?.exercises.library.history(named: name).recent ?? []
        return LibrarySessionHistory.focusing(on: workouts[fileName], named: name, in: recent)
      },
      priorBests: { [self] fileName in
        guard session == index.sessionID, let ordered = snapshot?.ordered,
          let position = ordered.firstIndex(where: { $0.fileName == fileName })
        else { return [:] }
        let older = ordered.dropFirst(position + 1).compactMap { $0.parsed?.exercises }
        return ExerciseHistoryLookup.bests(in: older)
      }
    )
  }

  func progressionPoints(_ name: String, customExercises: [CatalogExercise])
    -> [ExerciseProgressionPoint]
  {
    let key = ExerciseCatalog.key(name)
    let matched = customExercises.first {
      ExerciseCatalog.key($0.name) == key
        || $0.aliases.contains { ExerciseCatalog.key($0) == key }
    }
    return ExerciseProgression.points(
      in: snapshot?.exercises.sessions ?? [],
      matching: LibraryHistory.nameMatcher(name, exercise: matched),
      calendar: HistoryStatsDates.calendar)
  }
}
