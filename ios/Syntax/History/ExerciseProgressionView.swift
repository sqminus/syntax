import SwiftUI

struct ExerciseProgressionRoute: Hashable {
  let name: String
  let session: Int
}

struct ExerciseProgressionView: View {
  let name: String
  let points: [ExerciseProgressionPoint]
  var session: Int?

  var body: some View {
    List(points.reversed()) { point in
      if let session, let fileName = point.fileName {
        NavigationLink(point.day, value: HistoryWorkoutRoute(fileName: fileName, session: session))
      } else {
        Text(point.day)
      }
    }
    .navigationTitle(name)
    .overlay {
      if points.isEmpty { ContentUnavailableView("No sessions", systemImage: "calendar") }
    }
  }
}
