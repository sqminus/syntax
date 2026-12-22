import SwiftUI

struct LibrarySessionEntry: Equatable, Identifiable, Sendable {
  let id: String
  let fileName: String?
  let date: String
  let title: String
  let sets: [String]
  let summary: WorkoutSetSummary

  init(session: ExerciseHistoryLookup.IndexedSession, offset: Int, sets: [SetRecord]) {
    fileName = session.fileName
    id = session.fileName ?? "session-\(offset)"
    date = HistoryDateText.placement(session.headingDay).label
    title = session.title
    self.sets = sets.map(LibrarySessionHistory.setText)
    summary = WorkoutSetSummary(sets)
  }
}

enum LibrarySessionHistory {
  static let limit = 20

  static func focusing(
    on workout: HistoryWorkout?, named name: String, in recent: [LibrarySessionEntry]
  ) -> [LibrarySessionEntry] {
    guard let workout else { return recent }
    let rest = recent.filter { $0.id != workout.fileName }
    let selected =
      recent.first { $0.id == workout.fileName }
      ?? entries(named: name, in: ExerciseHistoryLookup.sessions(in: [workout])).first
    guard let selected else { return recent }
    return [selected] + rest.prefix(limit - 1)
  }

  /// Past sessions that logged this exercise, in the index's newest-first order.
  static func entries(
    named name: String,
    in sessions: [ExerciseHistoryLookup.IndexedSession],
    limit: Int = limit,
    exercise: CatalogExercise? = nil
  ) -> [LibrarySessionEntry] {
    let matches = LibraryHistory.nameMatcher(name, exercise: exercise)
    var found: [LibrarySessionEntry] = []
    for (offset, session) in sessions.enumerated() where found.count < limit {
      let sets = session.exercises.filter { matches($0.name) }.flatMap(\.sets)
      // An empty heading is not a past session.
      guard !sets.isEmpty else { continue }
      found.append(LibrarySessionEntry(session: session, offset: offset, sets: sets))
    }
    return found
  }

  static func setText(_ set: SetRecord) -> String {
    let measure: String
    switch set.body {
    case .load(let weight, let unit, _, let reps):
      measure = loadText(weight: weight, unit: unit, reps: reps)
    case .timed(let duration):
      measure = duration
    case .distance(let distance):
      measure = distance
    case .cardio(let distance, let duration, _):
      measure = "\(distance) × \(duration)"
    case .labeled(_, let value):
      measure = value
    }
    return set.warmup ? "\(measure) (W)" : measure
  }

  private static func loadText(weight: Double?, unit: SetUnitView, reps: UInt32) -> String {
    guard unit != .bodyweight, let weight else { return "BW × \(reps)" }
    let name = unit == .lbs ? "lbs" : "kg"
    return "\(WeightText.format(weight)) \(name) × \(reps)"
  }
}

struct LibrarySessionHistoryCard: View {
  var entries: [LibrarySessionEntry]
  var workoutDestination: (String) -> LibraryWorkoutDestination? = { _ in nil }
  @PaletteScheme private var colorScheme
  @State private var expansion: [String: Bool] = [:]

  var body: some View {
    VStack(alignment: .leading, spacing: DesignTokens.Spacing.xs) {
      Text("Session history")
        .font(DesignTokens.font(.label))
        .foregroundStyle(DesignTokens.color(.ink2, scheme: colorScheme))
        .accessibilityAddTraits(.isHeader)
        .accessibilityIdentifier("library-session-history")
      ForEach(entries) { entry in
        if entry.id != entries.first?.id { Divider() }
        row(entry)
      }
    }
    .syntaxCard()
  }

  private func row(_ entry: LibrarySessionEntry) -> some View {
    DisclosureGroup(
      isExpanded: Binding(
        get: { expansion[entry.id] ?? (entry.id == entries.first?.id) },
        set: { expansion[entry.id] = $0 }
      )
    ) {
      expandedRow(entry)
    } label: {
      ViewThatFits(in: .horizontal) {
        HStack(alignment: .center, spacing: DesignTokens.Spacing.md) {
          sessionTitle(entry).fixedSize(horizontal: true, vertical: false)
          Spacer(minLength: 0)
          sessionSummary(entry, alignment: .trailing).fixedSize(horizontal: true, vertical: false)
        }
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.xs) {
          sessionTitle(entry)
          sessionSummary(entry, alignment: .leading)
        }
      }
    }
    .disclosureGroupStyle(WorkoutReviewDisclosureStyle(id: "library-session-\(entry.id)"))
  }

  private func expandedRow(_ entry: LibrarySessionEntry) -> some View {
    VStack(alignment: .leading, spacing: DesignTokens.Spacing.xs) {
      ForEach(Array(entry.sets.enumerated()), id: \.offset) { index, set in
        HStack(alignment: .firstTextBaseline, spacing: DesignTokens.Spacing.md) {
          Text("\(index + 1)")
            .foregroundStyle(DesignTokens.color(.ink2, scheme: colorScheme))
          Text(set)
            .foregroundStyle(DesignTokens.color(.ink1, scheme: colorScheme))
        }
        .font(DesignTokens.font(.numeric))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Set \(index + 1), \(set)")
        .accessibilityIdentifier("library-session-set-\(entry.id)-\(index)")
      }
      if let fileName = entry.fileName, let destination = workoutDestination(fileName) {
        NavigationLink {
          destination
        } label: {
          Label("View workout", systemImage: "arrow.right")
            .font(DesignTokens.font(.label))
            .foregroundStyle(DesignTokens.color(.accent, scheme: colorScheme))
            .frame(minHeight: 44)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("library-view-workout-\(fileName)")
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(.bottom, DesignTokens.Spacing.sm)
  }

  private func sessionTitle(_ entry: LibrarySessionEntry) -> some View {
    VStack(alignment: .leading, spacing: 2) {
      Text(entry.date)
        .font(DesignTokens.font(.label))
        .foregroundStyle(DesignTokens.color(.ink1, scheme: colorScheme))
      Text(entry.title)
        .font(DesignTokens.font(.caption))
        .foregroundStyle(DesignTokens.color(.ink2, scheme: colorScheme))
    }
  }

  private func sessionSummary(_ entry: LibrarySessionEntry, alignment: HorizontalAlignment)
    -> some View
  {
    VStack(alignment: alignment, spacing: 2) {
      if let best = entry.summary.bestSet {
        Text(best)
          .font(DesignTokens.font(.label).monospacedDigit())
          .foregroundStyle(DesignTokens.color(.ink1, scheme: colorScheme))
      }
      Text(entry.summary.countLabel)
        .font(DesignTokens.font(.caption))
        .foregroundStyle(DesignTokens.color(.ink2, scheme: colorScheme))
    }
  }
}

struct LibraryWorkoutDestination: View {
  let workout: HistoryWorkout
  let actions: HistoryWorkoutActions?
  let delete: HistoryDeleteAction?

  var body: some View {
    HistoryDetailView(detail: HistoryDetailModel.make(workout))
      .environment(\.historyWorkoutActions, actions)
      .environment(\.historyDelete, delete)
  }
}
