import SwiftUI

struct HistoryCalendarDay: Equatable, Identifiable {
  var id: String
  var number: String
  var date: Date?
  var fileNames: [String]
  var plan = PlanningDay()

  var isCompleted: Bool { !fileNames.isEmpty }
  var isPlanned: Bool { !plan.planned.isEmpty }
  var hasGoalDeadline: Bool { !plan.goals.isEmpty }
}
