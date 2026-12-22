import SwiftUI

struct ExerciseProgressionRoute: Hashable {
  let name: String
  let session: Int
}

struct ExerciseProgressionView: View {
  let name: String
  let points: [ExerciseProgressionPoint]
  var session: Int?

  private var recent: [ExerciseProgressionPoint] {
    let today = Date()
    return points.filter {
      HistoryWindow.includes(day: $0.day, today: today, calendar: HistoryStatsDates.calendar)
    }
  }

  var body: some View {
    List(recent.reversed()) { point in
      if let session, let fileName = point.fileName {
        NavigationLink(point.day, value: HistoryWorkoutRoute(fileName: fileName, session: session))
      } else {
        Text(point.day)
      }
    }
    .navigationTitle(name)
    .overlay {
      if recent.isEmpty { ContentUnavailableView("No sessions", systemImage: "calendar") }
    }
  }
}
