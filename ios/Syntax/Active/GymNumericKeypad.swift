import SwiftUI
import UIKit

/// Docked large-target numeric keypad for gym logging on iPhone and iPad.
struct GymNumericKeypad: View {
  private static let keyHeight: CGFloat = 48
  private static let rowSpacing: CGFloat = DesignTokens.Spacing.xs
  private static let commitKeyHeight: CGFloat = keyHeight * 2 + rowSpacing

  @Bindable var keypad: GymKeypadState
  @PaletteScheme private var colorScheme
  @State private var tapFeedback: UIImpactFeedbackGenerator?

  var body: some View {
    VStack(spacing: DesignTokens.Spacing.sm) {
      actionStrip
      keypadGrid
    }
    .frame(maxWidth: 460)
    .frame(maxWidth: .infinity)
    .padding(.horizontal, DesignTokens.Spacing.sm)
    .padding(.top, DesignTokens.Spacing.sm)
    .padding(.bottom, DesignTokens.Spacing.sm)
    .background(DesignTokens.color(.surface1, scheme: colorScheme))
    .overlay(alignment: .top) {
      Rectangle()
        .fill(DesignTokens.color(.line, scheme: colorScheme))
        .frame(height: 1)
    }
    .fixedSize(horizontal: false, vertical: true)
    .onAppear {
      let feedback = UIImpactFeedbackGenerator(style: .light)
      feedback.prepare()
      tapFeedback = feedback
    }
  }

  private func playTap() {
    tapFeedback?.impactOccurred()
    tapFeedback?.prepare()
  }

  private var actionStrip: some View {
    HStack(spacing: DesignTokens.Spacing.xs) {
      if let step = keypad.stepLabel {
        stripButton("−\(step)", id: "keyboard-step-down", label: "Decrease by \(step)") {
          keypad.step(-1)
        }
        stripButton("+\(step)", id: "keyboard-step-up", label: "Increase by \(step)") {
          keypad.step(1)
        }
      }
      if let unit = keypad.unitToggleLabel {
        stripButton(unit.uppercased(), id: "keyboard-unit-toggle", label: "Switch unit \(unit)") {
          keypad.toggleUnit()
        }
      }
      if case .weight = keypad.focusedField {
        stripIcon("dumbbell", id: "keyboard-plates", label: "Plate calculator") {
          keypad.plateRequest = SetPlateRequest(
            field: keypad.focusedField, focus: keypad.activeFocus)
        }
      }
      Spacer(minLength: 2)
      stripIcon("chevron.left", id: "keyboard-prev", label: "Previous field") {
        keypad.movePrevious()
      }
      stripIcon("chevron.right", id: "keyboard-next", label: "Next field") {
        keypad.moveNext()
      }
      stripButton("Done", id: "keyboard-done", label: "Done", bold: true) {
        keypad.dismiss()
      }
    }
  }

  private var keypadGrid: some View {
    HStack(spacing: Self.rowSpacing) {
      VStack(spacing: Self.rowSpacing) {
        digitRow(["1", "2", "3"])
        digitRow(["4", "5", "6"])
        digitRow(["7", "8", "9"])
        bottomLeftRow
      }
      rightActionColumn
    }
    .fixedSize(horizontal: false, vertical: true)
  }

  private func digitRow(_ digits: [Character]) -> some View {
    HStack(spacing: Self.rowSpacing) {
      ForEach(digits, id: \.self) { digit in
        digitKey(digit)
      }
    }
  }

  private var bottomLeftRow: some View {
    HStack(spacing: Self.rowSpacing) {
      keyButton(title: ".", enabled: keypad.allowsDecimal, id: "keypad-dot") {
        keypad.insertDecimal()
      }
      digitKey("0")
      keyButton(title: "00", enabled: true, id: "keypad-00") {
        keypad.insertDigit("0")
        keypad.insertDigit("0")
      }
    }
  }

  private var rightActionColumn: some View {
    VStack(spacing: Self.rowSpacing) {
      utilityKey(title: "Clear", id: "keypad-clear") {
        keypad.clearField()
      }
      utilityIcon("delete.left", label: "Backspace", id: "keypad-backspace") {
        keypad.backspace()
      }
      commitKey
    }
    .frame(width: 82)
  }

  private func digitKey(_ digit: Character) -> some View {
    keyButton(title: String(digit), enabled: true, id: "keypad-\(digit)") {
      keypad.insertDigit(digit)
    }
  }

  private func keyButton(
    title: String, enabled: Bool, id: String, action: @escaping () -> Void
  ) -> some View {
    Button {
      playTap()
      action()
    } label: {
      Text(title)
        .font(.system(size: 22, weight: .semibold).monospacedDigit())
        .foregroundStyle(DesignTokens.color(enabled ? .ink1 : .ink3, scheme: colorScheme))
        .frame(maxWidth: .infinity)
        .frame(height: Self.keyHeight)
        .background(
          RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(DesignTokens.color(.surface2, scheme: colorScheme))
        )
    }
    .buttonStyle(.syntaxPressable)
    .disabled(!enabled)
    .accessibilityIdentifier(id)
  }

  private func utilityKey(title: String, id: String, action: @escaping () -> Void) -> some View {
    Button {
      playTap()
      action()
    } label: {
      Text(title)
        .font(DesignTokens.font(.label))
        .foregroundStyle(DesignTokens.color(.ink2, scheme: colorScheme))
        .frame(maxWidth: .infinity)
        .frame(height: Self.keyHeight)
        .background(
          RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(DesignTokens.color(.surface3, scheme: colorScheme))
        )
    }
    .buttonStyle(.syntaxPressable)
    .accessibilityIdentifier(id)
  }

  private func utilityIcon(
    _ symbol: String, label: String, id: String, action: @escaping () -> Void
  ) -> some View {
    Button {
      playTap()
      action()
    } label: {
      Image(systemName: symbol)
        .font(.system(size: 20, weight: .semibold))
        .foregroundStyle(DesignTokens.color(.ink1, scheme: colorScheme))
        .frame(maxWidth: .infinity)
        .frame(height: Self.keyHeight)
        .background(
          RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(DesignTokens.color(.surface3, scheme: colorScheme))
        )
    }
    .buttonStyle(.syntaxPressable)
    .accessibilityLabel(label)
    .accessibilityIdentifier(id)
  }

  private var commitKey: some View {
    let advances = keypad.nextEmptyRequiredField != nil
    let enabled = advances || keypad.canCommit
    return Button {
      if advances { playTap() }
      Task {
        if await keypad.commitCurrent() {
          UINotificationFeedbackGenerator().notificationOccurred(.success)
        }
      }
    } label: {
      Image(systemName: advances ? "arrow.right" : "checkmark")
        .font(.system(size: 22, weight: .bold))
        .foregroundStyle(
          DesignTokens.color(advances ? .onAccent : enabled ? .onGreen : .ink3, scheme: colorScheme)
        )
        .frame(maxWidth: .infinity)
        .frame(height: Self.commitKeyHeight)
        .background(
          RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(
              DesignTokens.color(
                advances ? .accent : enabled ? .green : .surface3, scheme: colorScheme))
        )
    }
    .buttonStyle(.syntaxPressable)
    .disabled(!enabled)
    .accessibilityLabel(advances ? "Next required field" : "Log set")
    .accessibilityIdentifier("keypad-commit")
  }

  private func stripButton(
    _ title: String, id: String, label: String, bold: Bool = false,
    action: @escaping () -> Void
  ) -> some View {
    Button {
      playTap()
      action()
    } label: {
      Text(title)
        .font(bold ? DesignTokens.font(.label) : DesignTokens.font(.caption).weight(.semibold))
        .monospacedDigit()
        .lineLimit(1)
        .foregroundStyle(DesignTokens.color(.ink1, scheme: colorScheme))
        .padding(.horizontal, 10)
        .frame(minHeight: 42)
        .background(
          RoundedRectangle(cornerRadius: 8, style: .continuous)
            .fill(DesignTokens.color(.surface2, scheme: colorScheme))
        )
    }
    .buttonStyle(.syntaxPressable)
    .accessibilityLabel(label)
    .accessibilityIdentifier(id)
  }

  private func stripIcon(
    _ symbol: String, id: String, label: String, action: @escaping () -> Void
  ) -> some View {
    Button {
      playTap()
      action()
    } label: {
      Image(systemName: symbol)
        .font(.system(size: 14, weight: .semibold))
        .foregroundStyle(DesignTokens.color(.ink1, scheme: colorScheme))
        .frame(width: 36, height: 42)
        .background(
          RoundedRectangle(cornerRadius: 8, style: .continuous)
            .fill(DesignTokens.color(.surface2, scheme: colorScheme))
        )
    }
    .buttonStyle(.syntaxPressable)
    .accessibilityLabel(label)
    .accessibilityIdentifier(id)
  }
}
