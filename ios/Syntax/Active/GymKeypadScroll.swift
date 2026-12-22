import SwiftUI

struct SetRowID: Hashable {
  let exercise: UInt32
  let row: Int
}

struct GymKeypadScroll: ViewModifier {
  let keypad: GymKeypadState
  let proxy: ScrollViewProxy

  private struct Selection: Equatable {
    let exercise: UInt32
    let field: FocusField
  }

  private var selection: Selection? {
    guard let exercise = keypad.activeFocus?.exercise.index, let field = keypad.focusedField
    else { return nil }
    return Selection(exercise: exercise, field: field)
  }

  func body(content: Content) -> some View {
    dismissOnDrag(content)
      .task(id: selection) {
        guard let selection else { return }
        await Task.yield()
        guard !Task.isCancelled else { return }
        withAnimation(.snappy) {
          proxy.scrollTo(
            SetRowID(exercise: selection.exercise, row: selection.field.row),
            anchor: .center)
        }
      }
  }

  @ViewBuilder
  private func dismissOnDrag(_ content: Content) -> some View {
    if #available(iOS 18, *) {
      content.onScrollPhaseChange { _, phase in
        if phase == .interacting && keypad.isVisible { keypad.dismiss() }
      }
    } else {
      content.simultaneousGesture(
        DragGesture(minimumDistance: 12).onChanged { drag in
          if keypad.isVisible && abs(drag.translation.height) > abs(drag.translation.width) {
            keypad.dismiss()
          }
        })
    }
  }
}
