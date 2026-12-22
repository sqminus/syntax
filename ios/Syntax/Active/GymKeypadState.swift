import SwiftUI
import UIKit

/// Shared state connecting the focused set field to the docked gym numeric keypad.
@MainActor
@Observable
final class GymKeypadState {
  weak var activeFocus: ExerciseFocusModel? {
    didSet {
      if oldValue !== activeFocus { revealedSetRow = nil }
    }
  }
  var focusedField: FocusField? {
    didSet {
      if oldValue != focusedField { revealedSetRow = nil }
    }
  }
  var revealedSetRow: SetRowID?
  var horizontalDragLocks = 0
  var replaceOnNextDigit = false
  var plateRequest: SetPlateRequest?

  var holdsHorizontalDrag: Bool { horizontalDragLocks > 0 }

  func lockHorizontalDrag() {
    horizontalDragLocks += 1
  }

  func unlockHorizontalDrag() {
    horizontalDragLocks = max(0, horizontalDragLocks - 1)
  }

  var isVisible: Bool {
    focusedField != nil && activeFocus != nil
  }

  var allowsDecimal: Bool {
    switch focusedField {
    case .weight, .load, .distance: true
    case .reps, .duration, nil: false
    }
  }

  var stepLabel: String? {
    guard let field = focusedField, let model = activeFocus else { return nil }
    switch field {
    case .weight(let row), .load(let row):
      return FocusKeyboardStep.weight(model.draft(at: row).unit)
    case .reps:
      return "1"
    case .distance(let row):
      return FocusKeyboardStep.distance(model.activeDistanceUnit(at: row))
    case .duration:
      return "15s"
    }
  }

  var unitToggleLabel: String? {
    guard let field = focusedField, let model = activeFocus else { return nil }
    switch field {
    case .weight(let row), .load(let row):
      return model.draft(at: row).unit == .lbs ? "lb" : "kg"
    case .distance(let row):
      return model.activeDistanceUnit(at: row).rawValue
    case .reps, .duration:
      return nil
    }
  }

  var canCommit: Bool {
    guard let field = focusedField, let model = activeFocus,
      canCommitRow(field.row, in: model)
    else { return false }
    return model.preparedDraft(at: field.row).spec() != nil
  }

  var nextEmptyRequiredField: FocusField? {
    guard let field = focusedField, let model = activeFocus,
      canCommitRow(field.row, in: model)
    else { return nil }
    let draft = model.draft(at: field.row)
    switch field {
    case .weight where draft.reps.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty:
      return .reps(field.row)
    case .load where draft.distance.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty:
      return .distance(field.row)
    default:
      return nil
    }
  }

  func focus(_ field: FocusField, in model: ExerciseFocusModel) {
    activeFocus = model
    focusedField = field
    replaceOnNextDigit = true
  }

  func dismiss() {
    focusedField = nil
    replaceOnNextDigit = false
    UIApplication.shared.sendAction(
      #selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
  }

  func insertDigit(_ digit: Character) {
    guard let field = focusedField, let model = activeFocus else { return }
    let replacing = replaceOnNextDigit
    replaceOnNextDigit = false
    updateField(field, in: model) { current in
      let base = replacing ? "" : current
      switch field {
      case .duration:
        return GymTimeFormatter.appending(digit, to: base)
      case .reps:
        return base.count < 4 ? base + String(digit) : current
      case .weight, .load, .distance:
        let digits = DistanceUnit.strippingUnit(from: base)
        return digits.count < 7 ? digits + String(digit) : current
      }
    }
  }

  func insertDecimal() {
    guard allowsDecimal, let field = focusedField, let model = activeFocus else { return }
    let replacing = replaceOnNextDigit
    replaceOnNextDigit = false
    updateField(field, in: model) { current in
      let raw = replacing ? "" : DistanceUnit.strippingUnit(from: current)
      guard raw.count < 7, !raw.contains(".") else { return current }
      return raw.isEmpty ? "0." : raw + "."
    }
  }

  func backspace() {
    guard let field = focusedField, let model = activeFocus else { return }
    replaceOnNextDigit = false
    updateField(field, in: model) { current in
      switch field {
      case .duration:
        return GymTimeFormatter.backspacing(from: current)
      case .distance:
        let stripped = DistanceUnit.strippingUnit(from: current)
        return stripped.isEmpty ? "" : String(stripped.dropLast())
      case .weight, .load, .reps:
        return current.isEmpty ? "" : String(current.dropLast())
      }
    }
  }

  func clearField() {
    guard let field = focusedField, let model = activeFocus else { return }
    replaceOnNextDigit = false
    updateField(field, in: model) { _ in "" }
  }

  func step(_ direction: Int) {
    guard let field = focusedField, let model = activeFocus else { return }
    replaceOnNextDigit = false
    model.step(field, direction: direction)
  }

  func toggleUnit() {
    guard let field = focusedField, let model = activeFocus else { return }
    switch field {
    case .weight(let row), .load(let row):
      model.toggleMassUnit(at: row)
    case .distance(let row):
      model.toggleDistanceUnit(at: row)
    case .reps, .duration:
      break
    }
  }

  func moveNext() {
    guard let field = focusedField, let model = activeFocus else { return }
    if let next = model.next(after: field) {
      focusedField = next
      replaceOnNextDigit = true
    } else {
      dismiss()
    }
  }

  func movePrevious() {
    guard let field = focusedField, let model = activeFocus else { return }
    if let prev = model.previous(before: field) {
      focusedField = prev
      replaceOnNextDigit = true
    }
  }

  @discardableResult
  func commitCurrent() async -> Bool {
    if let next = nextEmptyRequiredField, let model = activeFocus {
      focus(next, in: model)
      return false
    }
    guard canCommit, let field = focusedField, let model = activeFocus else { return false }
    let saved: Bool
    if field.row == model.editingIndex {
      saved = await model.saveEdit()
    } else {
      saved = await model.logCurrent()
    }
    if saved { dismiss() }
    return saved
  }

  private func canCommitRow(_ row: Int, in model: ExerciseFocusModel) -> Bool {
    row == model.editingIndex || row == model.exercise.sets.count
  }

  private func updateField(
    _ field: FocusField, in model: ExerciseFocusModel, transform: (String) -> String
  ) {
    model.updateDraft(at: field.row) { draft in
      switch field {
      case .weight: draft.weight = transform(draft.weight)
      case .reps: draft.reps = transform(draft.reps)
      case .load: draft.load = transform(draft.load)
      case .distance:
        draft.distanceUnit = model.activeDistanceUnit(at: field.row)
        draft.distance = transform(draft.distance)
      case .duration: draft.duration = transform(draft.duration)
      }
    }
  }
}

/// UITextField with suppressed system keyboard so the docked gym keypad drives input,
/// while keeping native first-responder, hardware keyboard, VoiceOver, and XCUITest support.
struct GymNumericTextField: UIViewRepresentable {
  let placeholder: String
  @Binding var text: String
  let isFocused: Bool
  let accessibilityLabel: String
  let accessibilityIdentifier: String
  let inkColor: UIColor
  let placeholderColor: UIColor
  let onFocus: () -> Void
  let onBlur: () -> Void

  func makeCoordinator() -> Coordinator {
    Coordinator(parent: self)
  }

  func makeUIView(context: Context) -> UITextField {
    let field = UITextField(frame: .zero)
    field.delegate = context.coordinator
    field.borderStyle = .none
    field.textAlignment = .center
    field.font = .monospacedDigitSystemFont(ofSize: 19, weight: .bold)
    field.adjustsFontSizeToFitWidth = true
    field.minimumFontSize = 13
    field.autocorrectionType = .no
    field.spellCheckingType = .no
    field.inputView = UIView(frame: .zero)
    field.inputAccessoryView = UIView(frame: .zero)
    field.inputAssistantItem.leadingBarButtonGroups = []
    field.inputAssistantItem.trailingBarButtonGroups = []
    field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    field.addTarget(
      context.coordinator, action: #selector(Coordinator.textChanged(_:)), for: .editingChanged)
    return field
  }

  func updateUIView(_ field: UITextField, context: Context) {
    context.coordinator.parent = self
    if field.text != text {
      field.text = text
    }
    field.textColor = inkColor
    field.isEnabled = context.environment.isEnabled
    field.attributedPlaceholder = NSAttributedString(
      string: placeholder,
      attributes: [
        .foregroundColor: placeholderColor,
        .font: UIFont.monospacedDigitSystemFont(ofSize: 17, weight: .semibold),
      ])
    field.accessibilityLabel = accessibilityLabel
    field.accessibilityIdentifier = accessibilityIdentifier
    if isFocused && field.isEnabled {
      if !field.isFirstResponder {
        DispatchQueue.main.async { [weak coordinator = context.coordinator] in
          if coordinator?.parent.isFocused == true && field.isEnabled {
            field.becomeFirstResponder()
          }
        }
      }
    } else if field.isFirstResponder {
      DispatchQueue.main.async { [weak coordinator = context.coordinator] in
        if coordinator?.parent.isFocused == false { field.resignFirstResponder() }
      }
    }
  }

  final class Coordinator: NSObject, UITextFieldDelegate {
    var parent: GymNumericTextField

    init(parent: GymNumericTextField) {
      self.parent = parent
    }

    func textFieldDidBeginEditing(_ textField: UITextField) {
      parent.onFocus()
      DispatchQueue.main.async {
        textField.selectedTextRange = textField.textRange(
          from: textField.beginningOfDocument, to: textField.endOfDocument)
      }
    }

    func textFieldDidEndEditing(_ textField: UITextField) {
      if parent.isFocused {
        parent.onBlur()
      }
    }

    @objc func textChanged(_ sender: UITextField) {
      parent.text = sender.text ?? ""
    }
  }
}
