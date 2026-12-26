import Foundation

enum TrainStartChoice: Equatable {
  case empty
  case routine(String, RoutineFile? = nil)
  case repeatLast(RepeatLastPlan)
  case upNext(NextWorkoutVault.Loaded)
  case scheduled(ScheduledSession)
  case calendar(ScheduledSession, URL)
}

enum TrainStartResult: Equatable {
  case started
  case failed(String)
  case noSession
}

@MainActor
struct TrainStart {
  let vault: VaultStore
  var upNextLink = UpNextLink()
  var scheduleLink = ScheduleLink()

  func begin(
    _ choice: TrainStartChoice, session: () -> ActiveWorkoutModel?
  ) async -> TrainStartResult {
    switch choice {
    case .empty: await empty(session: session)
    case .routine(let name, let cached): await routine(name, cached: cached, session: session)
    case .repeatLast(let plan): await repeatLast(plan, session: session)
    case .upNext(let loaded): await upNext(loaded, session: session)
    case .scheduled(let planned): await scheduled(planned, session: session)
    case .calendar(let planned, let root):
      await scheduled(planned, root: root, session: session)
    }
  }

  /// Resolve the routine before asking for a workout model.
  func routine(
    _ name: String, cached: RoutineFile? = nil, session: () -> ActiveWorkoutModel?
  ) async -> TrainStartResult {
    let routine: RoutineFile
    if let cached {
      routine = cached
    } else if let source = await routineMarkdown(name) {
      routine = RoutineFile.parse(source)
    } else {
      return .failed(String(localized: "Could not read that routine."))
    }
    guard !routine.exerciseNames.isEmpty else {
      return .failed(String(localized: "That routine has no exercises."))
    }
    guard let model = session() else { return .noSession }
    await WorkoutStarter().begin(
      title: routine.title.isEmpty ? name : routine.title,
      exercises: routine.exercises,
      model: model
    )
    guard model.stagedWorkout != nil else {
      return .failed(String(localized: "Could not start that routine."))
    }
    return .started
  }

  func empty(session: () -> ActiveWorkoutModel?) async -> TrainStartResult {
    guard let model = session() else { return .noSession }
    await WorkoutStarter().begin(
      title: RoutineGenerator.freestyleTitle, exerciseNames: [], model: model)
    guard model.stagedWorkout != nil else {
      return .failed(String(localized: "Could not start a workout."))
    }
    return .started
  }

  func repeatLast(
    _ plan: RepeatLastPlan, session: () -> ActiveWorkoutModel?
  ) async -> TrainStartResult {
    guard let model = session() else { return .noSession }
    await WorkoutStarter().begin(repeating: plan, model: model)
    guard model.stagedWorkout != nil else {
      return .failed(String(localized: "Could not start that workout."))
    }
    return .started
  }

  func upNext(
    _ loaded: NextWorkoutVault.Loaded, session: () -> ActiveWorkoutModel?
  ) async -> TrainStartResult {
    guard !loaded.file.exercises.isEmpty else {
      return .failed(String(localized: "Up Next has no exercises."))
    }
    guard let model = session() else { return .noSession }
    await WorkoutStarter().begin(
      title: loaded.file.displayTitle, exercises: loaded.file.exercises, note: loaded.file.note,
      model: model)
    guard model.stagedWorkout != nil else {
      return .failed(String(localized: "Could not start Up Next."))
    }
    model.updateStage { $0.upNext = (upNextLink, loaded.sha256) }
    return .started
  }

  func scheduled(
    _ planned: ScheduledSession, root: URL? = nil, session: () -> ActiveWorkoutModel?
  ) async -> TrainStartResult {
    guard !planned.exercises.isEmpty else {
      return .failed(String(localized: "That scheduled workout has no exercises."))
    }
    guard let model = session(), !model.hasWorkout else { return .noSession }
    await WorkoutStarter().begin(
      title: planned.title.isEmpty ? NextWorkoutFile.defaultTitle : planned.title,
      exercises: planned.exercises, note: planned.note, model: model, expectedRoot: root)
    guard model.stagedWorkout != nil else {
      return .failed(String(localized: "Could not start that scheduled workout."))
    }
    model.updateStage { $0.scheduled = (scheduleLink, planned.date, planned.revision) }
    return .started
  }

  private func routineMarkdown(_ name: String) async -> String? {
    guard case .success((let data, _)) = await vault.read(relativePath: "programs/\(name).md"),
      let source = String(data: data, encoding: .utf8)
    else { return nil }
    return source
  }
}
