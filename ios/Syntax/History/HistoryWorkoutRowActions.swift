import SwiftUI

/// The visible menu and long-press shortcut use the same actions.
struct HistoryWorkoutRowActions: ViewModifier {
  let fileName: String
  let title: String
  @Binding var pendingDelete: String?
  @Binding var routineRequest: HistoryRoutineRequest?
  @Binding var editRequest: HistoryEditRequest?

  func body(content: Content) -> some View {
    HStack(spacing: 0) {
      content
        .frame(maxWidth: .infinity, alignment: .leading)
        .contextMenu { menuItems }
      Menu {
        menuItems
      } label: {
        Image(systemName: "ellipsis")
          .frame(width: 44, height: 44)
          .contentShape(Rectangle())
      }
      .tint(.primary)
      .accessibilityLabel("Actions for \(title)")
      .accessibilityIdentifier("history-row-menu-\(fileName)")
    }
    .syntaxCard()
  }

  private var menuItems: some View {
    HistoryWorkoutMenuItems(
      fileName: fileName, title: title, routineRequest: $routineRequest,
      editRequest: $editRequest, pendingDelete: $pendingDelete)
  }
}

extension View {
  func historyWorkoutRowActions(
    fileName: String, title: String, pendingDelete: Binding<String?>,
    routineRequest: Binding<HistoryRoutineRequest?>, editRequest: Binding<HistoryEditRequest?>
  ) -> some View {
    modifier(
      HistoryWorkoutRowActions(
        fileName: fileName, title: title, pendingDelete: pendingDelete,
        routineRequest: routineRequest, editRequest: editRequest))
  }
}
