import SwiftUI
import UIKit

struct SwipeableSetRow<Content: View>: View {
  let id: SetRowID
  let actionTitle: String?
  let actionSymbol: String
  let actionIdentifier: String
  let allowsFullSwipe: Bool
  let onAction: () -> Void
  @ViewBuilder var content: Content

  @PaletteScheme private var colorScheme
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(GymKeypadState.self) private var keypad: GymKeypadState?
  @GestureState private var translation: CGFloat = 0
  private let revealWidth: CGFloat = 76
  private let fullSwipeWidth: CGFloat = 160

  private var isRevealed: Bool { keypad?.revealedSetRow == id }
  private var offset: CGFloat { offset(for: translation) }
  private var pastDetent: Bool {
    offset <= -(allowsFullSwipe ? fullSwipeWidth : revealWidth / 2)
  }

  var body: some View {
    content
      .offset(x: offset)
      .simultaneousGesture(swipeGesture, including: actionTitle == nil ? .subviews : .all)
      .simultaneousGesture(TapGesture().onEnded { setRevealed(false) })
      .background(alignment: .trailing) {
        if let actionTitle { trailingAction(title: actionTitle) }
      }
      .clipped()
      .accessibilityActions {
        if let actionTitle { Button(actionTitle, action: performAction) }
      }
      .sensoryFeedback(.selection, trigger: pastDetent) { _, new in new && translation != 0 }
      .onChange(of: actionTitle) { _, _ in clearReveal() }
      .onDisappear(perform: clearReveal)
  }

  private func trailingAction(title: String) -> some View {
    Button(action: performAction) {
      VStack(spacing: 2) {
        Image(systemName: actionSymbol)
          .font(.system(size: 14, weight: .semibold))
        Text(title)
          .font(DesignTokens.font(.caption).weight(.semibold))
      }
      .foregroundStyle(DesignTokens.color(.onRed, scheme: colorScheme))
      .frame(width: revealWidth)
      .frame(width: max(revealWidth, -offset), alignment: .trailing)
      .frame(maxHeight: .infinity)
      .background(
        DesignTokens.color(.red, scheme: colorScheme),
        in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
    .buttonStyle(.plain)
    .opacity(offset < -4 ? 1 : 0)
    .allowsHitTesting(isRevealed)
    .accessibilityHidden(!isRevealed)
    .accessibilityIdentifier(actionIdentifier)
  }

  private var swipeGesture: some Gesture {
    DragGesture(minimumDistance: 20)
      .updating($translation) { value, translation, _ in
        guard keypad?.holdsHorizontalDrag != true else { return }
        guard abs(value.translation.width) > abs(value.translation.height) else { return }
        translation = value.translation.width
      }
      .onChanged { value in
        guard keypad?.holdsHorizontalDrag != true else { return }
        if !isRevealed, abs(value.translation.width) > abs(value.translation.height) {
          setRevealed(false)
        }
      }
      .onEnded { value in
        guard keypad?.holdsHorizontalDrag != true else { return }
        guard abs(value.translation.width) > abs(value.translation.height) else { return }
        let end = offset(for: value.translation.width)
        if allowsFullSwipe && end <= -fullSwipeWidth {
          performAction()
        } else {
          setRevealed(end < -revealWidth / 2)
        }
      }
  }

  private func offset(for translation: CGFloat) -> CGFloat {
    guard actionTitle != nil else { return 0 }
    let base = isRevealed ? -revealWidth : 0
    let limit = allowsFullSwipe ? fullSwipeWidth + revealWidth : revealWidth + 16
    return min(0, max(-limit, base + translation))
  }

  private func clearReveal() {
    if isRevealed { keypad?.revealedSetRow = nil }
  }

  private func setRevealed(_ revealed: Bool) {
    let next = revealed ? id : nil
    guard keypad?.revealedSetRow != next else { return }
    withAnimation(reduceMotion ? nil : .snappy(duration: 0.2)) {
      keypad?.revealedSetRow = next
    }
  }

  private func performAction() {
    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
    setRevealed(false)
    onAction()
  }
}
