import Foundation

/// Plate calculator state that works both ways: a typed target solves the plates,
/// and tapped plates set the total.
struct PlateLoadout: Equatable {
  private(set) var unit: WeightUnit
  private(set) var bar: Double
  private(set) var weightText: String
  private(set) var manualPerSide: [Double]?

  init(initialWeight: Double?, unit: WeightUnit) {
    self.unit = unit
    bar = PlateCalculator.bars(for: unit)[0]
    weightText = initialWeight.map { WeightText.format($0) } ?? ""
  }

  var isManual: Bool { manualPerSide != nil }

  var breakdown: PlateBreakdown? {
    if let manualPerSide {
      let loaded = bar + 2 * manualPerSide.reduce(0, +)
      let fit: PlateBreakdown.Fit = manualPerSide.isEmpty ? .barOnly : .exact
      return PlateBreakdown(target: loaded, bar: bar, unit: unit, perSide: manualPerSide, fit: fit)
    }
    return PlateCalculator.parse(weightText).map {
      PlateCalculator.solve(target: $0, bar: bar, unit: unit)
    }
  }

  mutating func editWeight(_ text: String) {
    weightText = text
    manualPerSide = nil
  }

  mutating func addPlate(_ plate: Double) {
    guard plate > 0 else { return }
    let current = breakdown?.perSide ?? []
    let next = (current + [plate]).sorted(by: >)
    guard bar + 2 * next.reduce(0, +) <= PlateCalculator.maxTarget else { return }
    setManual(next)
  }

  mutating func removePlate(at index: Int) {
    var current = breakdown?.perSide ?? []
    guard current.indices.contains(index) else { return }
    current.remove(at: index)
    setManual(current)
  }

  mutating func clearPlates() {
    setManual([])
  }

  mutating func selectBar(_ next: Double) {
    bar = next
    if let manualPerSide { setManual(manualPerSide) }
  }

  mutating func selectUnit(_ next: WeightUnit) {
    guard next != unit else { return }
    unit = next
    bar = PlateCalculator.bars(for: next)[0]
    if isManual {
      manualPerSide = nil
      weightText = ""
    }
  }

  private mutating func setManual(_ perSide: [Double]) {
    manualPerSide = perSide
    weightText = WeightText.format(bar + 2 * perSide.reduce(0, +))
  }
}
