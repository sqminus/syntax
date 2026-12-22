import SwiftUI

struct HistoryWorkoutRoute: Hashable {
  let fileName: String
  let session: Int
}

struct HistoryWorkoutList: View {
  let snapshot: VaultWorkoutSnapshot
  let session: Int
  var query: String

  @PaletteScheme private var colorScheme
  @State private var pendingDelete: String?
  @State private var routineRequest: HistoryRoutineRequest?
  @State private var editRequest: HistoryEditRequest?

  var body: some View {
    let today = Date()
    let sections = sections(today: today)
    VStack(alignment: .leading, spacing: 16) {
      if sections.isEmpty {
        Text(HistoryListCopy.noMatches)
          .font(DesignTokens.font(.body))
          .foregroundStyle(DesignTokens.color(.ink2, scheme: colorScheme))
          .fixedSize(horizontal: false, vertical: true)
      } else {
        months(sections)
      }
    }
    .historyDeleteFlow(pending: $pendingDelete)
    .historyRoutineFlow(request: $routineRequest)
    .historyEditFlow(request: $editRequest)
    .modifier(SnapshotHistoryEditOpener(workouts: snapshot.ordered, request: $editRequest))
  }

  private func sections(today: Date) -> [HistoryMonthSection] {
    return HistoryListGrouping.sections(cards: visibleCards(today: today), query: query)
  }

  private func visibleCards(today: Date) -> [HistoryCardFacts] {
    let calendar = HistoryStatsDates.calendar
    return snapshot.cards.filter { card in
      HistoryWindow.includes(
        day: snapshot.workouts[card.fileName]?.headingDate, today: today, calendar: calendar)
    }
  }

  private func months(_ sections: [HistoryMonthSection]) -> some View {
    LazyVStack(alignment: .leading, spacing: DesignTokens.Spacing.section) {
      ForEach(sections) { section in
        VStack(alignment: .leading, spacing: 12) {
          HistoryMonthSummary(section: section)
          LazyVStack(alignment: .leading, spacing: 12) {
            ForEach(section.cards) { card in
              row(card)
            }
          }
        }
      }
    }
  }

  private func row(_ card: HistoryCardFacts) -> some View {
    NavigationLink(value: HistoryWorkoutRoute(fileName: card.fileName, session: session)) {
      HistoryWorkoutCard(card: card)
    }
    .buttonStyle(.plain)
    .accessibilityIdentifier("history-row-\(card.fileName)")
    .historyWorkoutRowActions(
      fileName: card.fileName, title: card.title, pendingDelete: $pendingDelete,
      routineRequest: $routineRequest, editRequest: $editRequest)
  }
}
