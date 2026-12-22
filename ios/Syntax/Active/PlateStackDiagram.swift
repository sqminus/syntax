import SwiftUI

/// Bar sleeve on the left, plates outward to the right, sized by weight.
/// With `remove`, tapping a plate takes it off each side.
struct PlateStackDiagram: View {
  let breakdown: PlateBreakdown
  var remove: ((Int) -> Void)?
  @PaletteScheme private var colorScheme

  var body: some View {
    let heaviest = PlateCalculator.plates(for: breakdown.unit).max() ?? 1
    HStack(spacing: 2) {
      RoundedRectangle(cornerRadius: 2, style: .continuous)
        .fill(DesignTokens.color(.ink3, scheme: colorScheme))
        .frame(width: 10, height: 34)
        .accessibilityHidden(true)
      ForEach(Array(breakdown.perSide.enumerated()), id: \.offset) { item in
        plateButton(item.element, index: item.offset, heaviest: heaviest)
      }
      Rectangle()
        .fill(DesignTokens.color(.ink3, scheme: colorScheme))
        .frame(height: 8)
        .frame(minWidth: 24, maxWidth: .infinity)
        .accessibilityHidden(true)
    }
    .frame(maxWidth: .infinity, minHeight: 120)
    .padding(.horizontal, DesignTokens.Spacing.md)
    .syntaxCard(padding: DesignTokens.Spacing.md)
    .accessibilityElement(children: remove == nil ? .ignore : .contain)
    .accessibilityLabel(accessibilityText)
    .accessibilityIdentifier("plate-calculator-diagram")
  }

  @ViewBuilder
  private func plateButton(_ weight: Double, index: Int, heaviest: Double) -> some View {
    if let remove {
      Button {
        remove(index)
      } label: {
        plate(weight, heaviest: heaviest)
      }
      .buttonStyle(.syntaxPressable)
      .accessibilityLabel("Remove \(WeightText.format(weight)) \(breakdown.unit.rawValue) plate")
      .accessibilityIdentifier("plate-calculator-diagram-plate-\(index)")
    } else {
      plate(weight, heaviest: heaviest)
    }
  }

  private func plate(_ weight: Double, heaviest: Double) -> some View {
    let ratio = max(0.35, sqrt(weight / heaviest))
    let height = 110 * ratio
    return RoundedRectangle(cornerRadius: 3, style: .continuous)
      .fill(DesignTokens.color(ratio > 0.6 ? .ink1 : .ink2, scheme: colorScheme))
      .frame(width: weight >= heaviest / 4 ? 14 : 11, height: height)
      .overlay {
        Text(WeightText.format(weight))
          .font(DesignTokens.font(.caption).monospacedDigit().bold())
          .foregroundStyle(DesignTokens.color(.surface0, scheme: colorScheme))
          .lineLimit(1)
          .minimumScaleFactor(0.6)
          .frame(width: height)
          .rotationEffect(.degrees(-90))
      }
      .contentShape(Rectangle())
  }

  private var accessibilityText: String {
    guard !breakdown.perSide.isEmpty else { return "Empty bar" }
    let plates = breakdown.perSide.map { WeightText.format($0) }.joined(separator: ", ")
    return "Each side: \(plates) \(breakdown.unit.rawValue)"
  }
}
