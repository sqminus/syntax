import SwiftUI

struct MuscleMapView: View {
  let primaryMuscles: [String]
  let secondaryMuscles: [String]
  var compact: Bool

  @PaletteScheme private var colorScheme

  var body: some View {
    let primary = Set(primaryMuscles.flatMap(ExerciseMuscle.matching))
    let secondary = Set(secondaryMuscles.flatMap(ExerciseMuscle.matching)).subtracting(primary)
    if compact {
      let side = MuscleMapSide.preferred(primary: primary, secondary: secondary)
      figure(side, primary: primary, secondary: secondary)
        .accessibilityHidden(true)
    } else {
      VStack(alignment: .leading, spacing: DesignTokens.Spacing.md) {
        HStack(spacing: DesignTokens.Spacing.lg) {
          labeledFigure(.front, primary: primary, secondary: secondary)
          labeledFigure(.back, primary: primary, secondary: secondary)
        }
        ExerciseMuscleLegend(primaryMuscles: primaryMuscles, secondaryMuscles: secondaryMuscles)
      }
      .syntaxCard()
      .accessibilityIdentifier("exercise-muscle-map")
    }
  }

  private func labeledFigure(
    _ side: MuscleMapSide, primary: Set<ExerciseMuscle>, secondary: Set<ExerciseMuscle>
  ) -> some View {
    VStack(spacing: DesignTokens.Spacing.xs) {
      figure(side, primary: primary, secondary: secondary)
        .frame(height: 190)
        .accessibilityHidden(true)
      Text(side == .front ? String(localized: "Front") : String(localized: "Back"))
        .font(DesignTokens.font(.caption))
        .foregroundStyle(DesignTokens.color(.ink2, scheme: colorScheme))
        .accessibilityHidden(true)
    }
    .frame(maxWidth: .infinity)
  }

  private func figure(
    _ side: MuscleMapSide, primary: Set<ExerciseMuscle>, secondary: Set<ExerciseMuscle>
  ) -> some View {
    Canvas { context, size in
      let scale = min(size.width / 106, size.height / 202)
      let origin = CGPoint(x: size.width / 2, y: (size.height - 198 * scale) / 2)
      let outline = MuscleMapSide.path(MuscleMapSide.outline, mirrored: true)
      let transform = CGAffineTransform(a: scale, b: 0, c: 0, d: scale, tx: origin.x, ty: origin.y)
      let body = outline.applying(transform)
      context.fill(body, with: .color(DesignTokens.color(.surface2, scheme: colorScheme)))
      context.stroke(
        body, with: .color(DesignTokens.color(.ink3, scheme: colorScheme)), lineWidth: 0.7)
      for region in side.regions {
        let path = region.path.applying(transform)
        context.fill(
          path, with: .color(regionColor(region.muscle, primary: primary, secondary: secondary)))
      }
    }
  }

  private func regionColor(
    _ muscle: ExerciseMuscle, primary: Set<ExerciseMuscle>, secondary: Set<ExerciseMuscle>
  ) -> Color {
    if primary.contains(muscle) {
      return ExerciseMuscleLegend.tint(primary: true, scheme: colorScheme)
    }
    if secondary.contains(muscle) {
      return ExerciseMuscleLegend.tint(primary: false, scheme: colorScheme)
    }
    return DesignTokens.color(.ink3, scheme: colorScheme).opacity(0.24)
  }

}

struct ExerciseMuscleLegend: View {
  let primaryMuscles: [String]
  let secondaryMuscles: [String]

  @PaletteScheme private var colorScheme

  var body: some View {
    VStack(alignment: .leading, spacing: DesignTokens.Spacing.xs) {
      legend(
        String(localized: "Primary"), names: primaryMuscles,
        color: Self.tint(primary: true, scheme: colorScheme))
      legend(
        String(localized: "Secondary"), names: secondaryMuscles,
        color: Self.tint(primary: false, scheme: colorScheme))
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  static func tint(primary: Bool, scheme: ColorScheme) -> Color {
    DesignTokens.color(.accent, scheme: scheme).opacity(primary ? 1 : 0.38)
  }

  @ViewBuilder
  private func legend(_ title: String, names: [String], color: Color) -> some View {
    if !names.isEmpty {
      HStack(alignment: .firstTextBaseline, spacing: DesignTokens.Spacing.xs) {
        Text(title)
          .font(DesignTokens.font(.label))
          .foregroundStyle(DesignTokens.color(.ink2, scheme: colorScheme))
        Circle().fill(color).frame(width: 8, height: 8)
          .accessibilityHidden(true)
        Text(
          names.map { ExerciseCatalog.terms["muscle." + $0] ?? CustomExerciseTaxonomy.label($0) }
            .joined(separator: ", ")
        )
        .font(DesignTokens.font(.body))
        .foregroundStyle(DesignTokens.color(.ink1, scheme: colorScheme))
      }
      .accessibilityElement(children: .combine)
    }
  }
}

private enum MuscleMapSide {
  case front, back

  static func preferred(primary: Set<ExerciseMuscle>, secondary: Set<ExerciseMuscle>) -> Self {
    let frontPrimary = primary.intersection(front.muscles).count
    let backPrimary = primary.intersection(back.muscles).count
    if frontPrimary != backPrimary { return backPrimary > frontPrimary ? .back : .front }
    return secondary.intersection(back.muscles).count > secondary.intersection(front.muscles).count
      ? .back : .front
  }

  private var muscles: Set<ExerciseMuscle> { Set(regions.map(\.muscle)) }

  var regions: [Region] {
    switch self {
    case .front: Self.frontRegions + Self.sharedRegions
    case .back: Self.backRegions + Self.sharedRegions
    }
  }

  struct Region {
    let muscle: ExerciseMuscle
    let path: Path

    init(_ muscle: ExerciseMuscle, _ points: [CGPoint]) {
      self.muscle = muscle
      let half = MuscleMapSide.path(points, mirrored: false)
      var shape = half
      shape.addPath(half, transform: CGAffineTransform(scaleX: -1, y: 1))
      path = shape
    }
  }

  static func path(_ points: [CGPoint], mirrored: Bool) -> Path {
    let contour =
      mirrored
      ? points + points.reversed().dropFirst().dropLast().map { CGPoint(x: -$0.x, y: $0.y) }
      : points
    var result = Path()
    for index in contour.indices {
      let point = contour[index]
      let next = contour[(index + 1) % contour.count]
      let midpoint = CGPoint(x: (point.x + next.x) / 2, y: (point.y + next.y) / 2)
      if index == 0 {
        result.move(to: midpoint)
      } else {
        result.addQuadCurve(to: midpoint, control: point)
      }
    }
    if let first = contour.first, contour.count > 1 {
      let next = contour[1]
      result.addQuadCurve(
        to: CGPoint(x: (first.x + next.x) / 2, y: (first.y + next.y) / 2), control: first)
      result.closeSubpath()
    }
    return result
  }

  static let outline: [CGPoint] = [
    p(0, 1), p(9, 1), p(12, 9), p(11, 21), p(7, 27), p(8, 32),
    p(20, 36), p(31, 39), p(36, 48), p(38, 64), p(41, 77), p(46, 92),
    p(47, 104), p(51, 112), p(50, 121), p(46, 124), p(43, 115), p(40, 118),
    p(40, 106), p(34, 91), p(31, 80), p(27, 70), p(26, 59), p(22, 65), p(19, 79),
    p(23, 92), p(24, 108), p(21, 126), p(18, 143), p(18, 153), p(19, 164),
    p(15, 183), p(15, 188), p(20, 193), p(20, 197), p(7, 197), p(5, 192),
    p(7, 180), p(7, 167), p(6, 154), p(7, 144), p(4, 127), p(3, 113), p(0, 109),
  ]

  private static let frontRegions: [Region] = [
    Region(.chest, [p(2, 39), p(15, 38), p(25, 44), p(22, 54), p(12, 59), p(2, 55)]),
    Region(.frontDelts, [p(19, 37), p(29, 39), p(34, 45), p(29, 54), p(24, 50)]),
    Region(.biceps, [p(28, 55), p(35, 53), p(37, 66), p(34, 76), p(30, 72)]),
    Region(.core, [p(2, 59), p(13, 60), p(12, 75), p(9, 89), p(2, 96)]),
    Region(.obliques, [p(16, 59), p(22, 56), p(19, 71), p(17, 82), p(12, 86)]),
    Region(.hipFlexors, [p(11, 87), p(17, 83), p(21, 94), p(17, 101), p(8, 96)]),
    Region(.quads, [p(10, 100), p(21, 102), p(21, 116), p(16, 140), p(11, 137), p(9, 122)]),
    Region(.adductors, [p(3, 99), p(8, 104), p(8, 121), p(10, 136), p(6, 127)]),
    Region(.calves, [p(15, 150), p(18, 159), p(15, 173), p(12, 180), p(13, 162)]),
  ]

  private static let backRegions: [Region] = [
    Region(.traps, [p(2, 28), p(8, 31), p(21, 37), p(11, 43), p(2, 62)]),
    Region(.rearDelts, [p(19, 38), p(30, 39), p(34, 46), p(29, 54), p(23, 50)]),
    Region(.upperBack, [p(12, 43), p(20, 42), p(23, 52), p(16, 58), p(7, 58)]),
    Region(.lats, [p(22, 53), p(26, 56), p(21, 68), p(17, 81), p(9, 73), p(5, 62)]),
    Region(.lowerBack, [p(2, 64), p(7, 71), p(14, 83), p(7, 90), p(2, 88)]),
    Region(.triceps, [p(28, 55), p(35, 53), p(37, 66), p(34, 77), p(30, 70)]),
    Region(.glutes, [p(3, 91), p(13, 85), p(21, 92), p(22, 105), p(15, 112), p(7, 108)]),
    Region(.hamstrings, [p(6, 111), p(13, 115), p(21, 110), p(18, 129), p(14, 142), p(8, 133)]),
    Region(.calves, [p(10, 147), p(16, 147), p(18, 160), p(15, 174), p(11, 182), p(7, 164)]),
  ]

  private static let sharedRegions: [Region] = [
    Region(.neck, [p(2, 23), p(7, 23), p(7, 31), p(13, 35), p(2, 34)]),
    Region(.sideDelts, [p(32, 43), p(35, 46), p(36, 54), p(31, 54), p(30, 51)]),
    Region(.forearms, [p(34, 79), p(39, 76), p(44, 92), p(45, 104), p(41, 102), p(36, 89)]),
    Region(.abductors, [p(19, 84), p(22, 89), p(24, 100), p(22, 111), p(19, 99)]),
  ]

  private static func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
}
