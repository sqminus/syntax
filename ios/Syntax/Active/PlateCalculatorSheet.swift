import SwiftUI

/// Works out the plates for one side of a barbell, from a target or from tapped plates.
/// Nothing here is written to the vault.
struct PlateCalculatorSheet: View {
  private let apply: ((PlateBreakdown) -> Void)?
  @State private var loadout: PlateLoadout
  @PaletteScheme private var colorScheme
  @Environment(\.dismiss) private var dismiss
  @FocusState private var weightFocused: Bool

  init(initialWeight: Double?, unit: WeightUnit, apply: ((PlateBreakdown) -> Void)? = nil) {
    self.apply = apply
    _loadout = State(initialValue: PlateLoadout(initialWeight: initialWeight, unit: unit))
  }

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.lg) {
          inputs
          if let breakdown = loadout.breakdown {
            PlateStackDiagram(breakdown: breakdown) { loadout.removePlate(at: $0) }
            result(breakdown)
          }
          PlatePicker(unit: loadout.unit) { loadout.addPlate($0) }
          if let apply, let breakdown = loadout.breakdown {
            applyButton(breakdown, action: apply)
          }
        }
        .padding(DesignTokens.Spacing.lg)
        .frame(maxWidth: 560, alignment: .leading)
        .frame(maxWidth: .infinity)
      }
      .scrollDismissesKeyboard(.interactively)
      .syntaxScreenBackground(colorScheme)
      .navigationTitle("Plates")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar { toolbar }
    }
    .presentationDetents([.medium, .large])
    .accessibilityIdentifier("plate-calculator")
  }

  @ToolbarContentBuilder
  private var toolbar: some ToolbarContent {
    ToolbarItem(placement: .topBarTrailing) {
      Button("Done") { dismiss() }
        .font(DesignTokens.font(.label))
        .foregroundStyle(DesignTokens.color(.ink1, scheme: colorScheme))
        .accessibilityIdentifier("plate-calculator-done")
    }
    ToolbarItemGroup(placement: .keyboard) {
      Spacer()
      Button("Done") { weightFocused = false }
        .font(DesignTokens.font(.label))
        .foregroundStyle(DesignTokens.color(.ink1, scheme: colorScheme))
    }
  }

  private func applyButton(
    _ breakdown: PlateBreakdown, action: @escaping (PlateBreakdown) -> Void
  ) -> some View {
    Button("Apply \(WeightText.format(breakdown.loaded)) \(breakdown.unit.rawValue)") {
      action(breakdown)
      dismiss()
    }
    .buttonStyle(.syntaxPrimary(fullWidth: true))
    .accessibilityIdentifier("plate-calculator-apply")
  }

  private var weightBinding: Binding<String> {
    Binding(get: { loadout.weightText }, set: { loadout.editWeight($0) })
  }

  private var unitBinding: Binding<WeightUnit> {
    Binding(get: { loadout.unit }, set: { loadout.selectUnit($0) })
  }

  private var barBinding: Binding<Double> {
    Binding(get: { loadout.bar }, set: { loadout.selectBar($0) })
  }

  private var inputs: some View {
    VStack(alignment: .leading, spacing: DesignTokens.Spacing.md) {
      HStack(spacing: DesignTokens.Spacing.sm) {
        weightField
        Picker("Unit", selection: unitBinding) {
          ForEach(WeightUnit.allCases) { Text($0.rawValue).tag($0) }
        }
        .pickerStyle(.segmented)
        .fixedSize()
        .accessibilityIdentifier("plate-calculator-unit")
      }
      HStack(spacing: DesignTokens.Spacing.sm) {
        Text("Bar")
          .font(DesignTokens.font(.label))
          .foregroundStyle(DesignTokens.color(.ink2, scheme: colorScheme))
        Picker("Bar", selection: barBinding) {
          ForEach(PlateCalculator.bars(for: loadout.unit), id: \.self) { weight in
            Text("\(WeightText.format(weight)) \(loadout.unit.rawValue)").tag(weight)
          }
        }
        .pickerStyle(.segmented)
        .accessibilityIdentifier("plate-calculator-bar")
      }
    }
    .syntaxCard(padding: DesignTokens.Spacing.md)
  }

  private var weightField: some View {
    HStack(spacing: DesignTokens.Spacing.sm) {
      TextField("Target", text: weightBinding)
        .keyboardType(.decimalPad)
        .focused($weightFocused)
        .font(DesignTokens.font(.numericLarge))
        .foregroundStyle(DesignTokens.color(.ink1, scheme: colorScheme))
        .accessibilityLabel("Target weight")
        .accessibilityIdentifier("plate-calculator-weight")
      Image(systemName: "pencil")
        .font(DesignTokens.font(.label))
        .foregroundStyle(DesignTokens.color(.ink3, scheme: colorScheme))
        .accessibilityHidden(true)
    }
    .padding(.horizontal, DesignTokens.Spacing.md)
    .padding(.vertical, DesignTokens.Spacing.xs)
    .background(inputShape.fill(DesignTokens.color(.surface2, scheme: colorScheme)))
    .overlay(
      inputShape.strokeBorder(
        DesignTokens.color(weightFocused ? .ink2 : .line, scheme: colorScheme), lineWidth: 1)
    )
    .contentShape(inputShape)
    .onTapGesture { weightFocused = true }
  }

  private var inputShape: RoundedRectangle {
    RoundedRectangle(cornerRadius: DesignTokens.radius(.control), style: .continuous)
  }

  private func result(_ breakdown: PlateBreakdown) -> some View {
    VStack(alignment: .leading, spacing: DesignTokens.Spacing.xs) {
      HStack {
        SyntaxSectionLabel("Each side")
        Spacer()
        if !breakdown.perSide.isEmpty {
          Button("Clear") { loadout.clearPlates() }
            .buttonStyle(.syntaxChip(selected: false))
            .accessibilityIdentifier("plate-calculator-clear")
        }
      }
      Text(perSideLine(breakdown))
        .font(DesignTokens.font(.numeric))
        .foregroundStyle(DesignTokens.color(.ink1, scheme: colorScheme))
        .accessibilityIdentifier("plate-calculator-per-side")
      Text(PlateCalculator.note(for: breakdown))
        .font(DesignTokens.font(.caption))
        .foregroundStyle(DesignTokens.color(noteTone(breakdown), scheme: colorScheme))
        .accessibilityIdentifier("plate-calculator-note")
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .syntaxCard(padding: DesignTokens.Spacing.md)
  }

  private func perSideLine(_ breakdown: PlateBreakdown) -> String {
    guard !breakdown.perSide.isEmpty else { return "No plates" }
    return breakdown.perSide.map { WeightText.format($0) }.joined(separator: " + ")
  }

  private func noteTone(_ breakdown: PlateBreakdown) -> DesignTokens.ColorName {
    if case .remainder = breakdown.fit { return .ink1 }
    return .ink2
  }
}

/// One chip per plate size; a tap loads that plate on each side.
struct PlatePicker: View {
  let unit: WeightUnit
  let add: (Double) -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: DesignTokens.Spacing.sm) {
      SyntaxSectionLabel("Add plates")
      LazyVGrid(
        columns: [GridItem(.adaptive(minimum: 64), spacing: DesignTokens.Spacing.sm)],
        alignment: .leading, spacing: DesignTokens.Spacing.sm
      ) {
        ForEach(PlateCalculator.plates(for: unit), id: \.self) { plate in
          Button {
            add(plate)
          } label: {
            Text("+\(WeightText.format(plate))").monospacedDigit().frame(maxWidth: .infinity)
          }
          .buttonStyle(.syntaxChip(selected: false))
          .accessibilityLabel("Add \(WeightText.format(plate)) \(unit.rawValue) plate")
          .accessibilityIdentifier("plate-calculator-add-\(WeightText.format(plate))")
        }
      }
    }
    .syntaxCard(padding: DesignTokens.Spacing.md)
  }
}
