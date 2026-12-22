import Foundation

struct VaultWorkoutSnapshot: Sendable {
  let ordered: [HistoryWorkout]
  let workouts: [String: HistoryWorkout]
  let rows: [HistoryRow]
  let cards: [HistoryCardFacts]
  let sections: [HistoryMonthSection]
  let filesByDay: [String: [String]]
  let trainedDays: Set<String>
  let records: [HistoryRecordRow]
  let exercises: ExerciseHistoryData
  let repeatCandidates: [RepeatLastPlan]

  init(_ workouts: [HistoryWorkout]) {
    ordered = HistoryListModel.ordered(workouts)
    self.workouts = Dictionary(uniqueKeysWithValues: ordered.map { ($0.fileName, $0) })
    rows = ordered.map(HistoryListModel.row)
    cards = HistoryListGrouping.cards(from: ordered, catalog: ExerciseCatalog.bundled)
    sections = HistoryListGrouping.sections(cards: cards, query: "")
    var days: [String: [String]] = [:]
    for workout in ordered {
      guard let day = workout.headingDate else { continue }
      days[day, default: []].append(workout.fileName)
    }
    filesByDay = days
    let sessions = ExerciseHistoryLookup.sessions(in: ordered)
    trainedDays = Set(sessions.compactMap(\.headingDay))
    records = HistoryPersonalRecords.rows(inNewestFirst: sessions)
    exercises = ExerciseHistoryData(sessions: sessions)
    repeatCandidates = RepeatLastPlan.candidates(in: ordered)
  }
}
