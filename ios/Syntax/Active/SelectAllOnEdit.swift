import UIKit

/// A set row opens with last time's numbers, so the first keystroke should
/// replace them instead of being typed in front of them.
@MainActor
enum SelectAllOnEdit {
  private static var observer: NSObjectProtocol?
  private static let numericKeyboards: Set<UIKeyboardType> = [
    .decimalPad, .numberPad, .numbersAndPunctuation,
  ]

  static func install() {
    guard observer == nil else { return }
    observer = NotificationCenter.default.addObserver(
      forName: UITextField.textDidBeginEditingNotification, object: nil, queue: .main
    ) { note in
      guard let field = note.object as? UITextField else { return }
      MainActor.assumeIsolated { selectNumericText(field) }
    }
  }

  private static func selectNumericText(_ field: UITextField) {
    guard numericKeyboards.contains(field.keyboardType) || field.inputView != nil else { return }
    let initialText = field.text
    // WORKAROUND: UIKit places the caret after this notification; select on the next turn and confirm once.
    selectAll(in: field, expecting: initialText)
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
      selectAll(in: field, expecting: initialText)
    }
  }

  private static func selectAll(in field: UITextField, expecting text: String?) {
    DispatchQueue.main.async {
      guard field.isFirstResponder, field.text == text else { return }
      field.selectedTextRange = field.textRange(
        from: field.beginningOfDocument, to: field.endOfDocument)
    }
  }
}
