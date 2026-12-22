import SwiftUI

/// Which value columns a set table shows between PREVIOUS and the check button.
enum SetTableKind: Equatable {
  case load(MassUnitSpec)
  case bodyweight
  case timed
  case cardio(DistanceUnit)
  case loadedDistance(MassUnitSpec, DistanceUnit)

  var valueHeaders: [String] {
    switch self {
    case .load(let unit): [unit == .lbs ? "LB" : "KG", "REPS"]
    case .bodyweight: ["REPS"]
    case .timed: ["TIME"]
    case .cardio(let dist): [dist.headerLabel, "TIME"]
    case .loadedDistance(let mass, let dist):
      [mass == .lbs ? "LB" : "KG", dist.headerLabel, "TIME"]
    }
  }

  var distanceUnit: DistanceUnit? {
    switch self {
    case .cardio(let dist), .loadedDistance(_, let dist): dist
    default: nil
    }
  }

  func accepts(_ set: SetRecord) -> Bool {
    switch (self, set.body) {
    case (.load, .load), (.bodyweight, .load), (.timed, .timed),
      (.cardio, .cardio), (.cardio, .distance),
      (.loadedDistance, .cardio), (.loadedDistance, .distance):
      true
    default: false
    }
  }

  static func resolve(
    cardio: Bool, timed: Bool, loadedDistance: Bool = false,
    distanceUnit: DistanceUnit? = nil, draft: SetEntryDraft
  ) -> SetTableKind {
    let dist = distanceUnit ?? draft.distanceUnit
    if loadedDistance { return .loadedDistance(draft.unit, dist) }
    if cardio { return .cardio(dist) }
    if timed { return .timed }
    if draft.bodyweight { return .bodyweight }
    return .load(draft.unit)
  }

  static func resolve(
    exercise: ExerciseRecord, preferred: MassUnitSpec = WeightUnit.preferred().mass,
    modeOverride: ExerciseLoggingMode? = nil, distanceUnitOverride: DistanceUnit? = nil
  ) -> SetTableKind {
    let dist = distanceUnitOverride ?? FocusExerciseKind.defaultDistanceUnit(for: exercise)
    if let modeOverride {
      switch modeOverride {
      case .loadDist: return .loadedDistance(preferred, dist)
      case .distTime: return .cardio(dist)
      case .timed: return .timed
      case .loadReps: return .load(preferred)
      }
    }
    if FocusExerciseKind.isLoadedDistance(exercise) {
      let mass = lastMassUnit(in: exercise) ?? preferred
      return .loadedDistance(mass, dist)
    }
    if FocusExerciseKind.isCardio(exercise) { return .cardio(dist) }
    if FocusExerciseKind.isTimedOnly(exercise) { return .timed }
    guard let last = exercise.sets.last, case .load(_, let unit, _, _) = last.body else {
      return .load(preferred)
    }
    switch unit {
    case .bodyweight: return .bodyweight
    case .lbs: return .load(.lbs)
    case .kg: return .load(.kg)
    }
  }

  private static func lastMassUnit(in exercise: ExerciseRecord) -> MassUnitSpec? {
    for set in exercise.sets.reversed() {
      if case .cardio(_, _, let load) = set.body, let load {
        return load.unit == .lbs ? .lbs : .kg
      }
    }
    return nil
  }
}

/// Column widths shared by the header and every row so the cells line up. The SET and check
/// columns are full 44 pt touch targets around a smaller visible tile.
struct SetTableMetrics: DynamicProperty {
  @Environment(\.dynamicTypeSize) private var typeSize
  @ScaledMetric(relativeTo: .body) var set: CGFloat = 44
  @ScaledMetric(relativeTo: .body) var value: CGFloat = 64
  @ScaledMetric(relativeTo: .body) var check: CGFloat = 44
  @ScaledMetric(relativeTo: .body) var tile: CGFloat = 36
  @ScaledMetric(relativeTo: .body) var row: CGFloat = 44
  let spacing: CGFloat = DesignTokens.Spacing.sm

  var stacksValues: Bool { typeSize.isAccessibilitySize }
  var valueWidth: CGFloat? { stacksValues ? nil : value }
  var timerButtonSpace: CGFloat { stacksValues ? 0 : 44 + DesignTokens.Spacing.xs }
  var timedWidth: CGFloat? { valueWidth.map { $0 + timerButtonSpace } }
}

struct SetTableHeader: View {
  let kind: SetTableKind
  var onToggleDistanceUnit: (() -> Void)? = nil
  @PaletteScheme private var colorScheme
  private let metrics = SetTableMetrics()

  var body: some View {
    if !metrics.stacksValues {
      columns
    }
  }

  private var columns: some View {
    HStack(spacing: metrics.spacing) {
      label("SET").frame(width: metrics.set)
      label("PREVIOUS").frame(maxWidth: .infinity)
      ForEach(kind.valueHeaders, id: \.self) { header in
        headerCell(header).frame(width: metrics.value)
          .padding(.trailing, kind == .timed ? metrics.timerButtonSpace : 0)
      }
      Image(systemName: "checkmark")
        .font(DesignTokens.font(.columnHeader))
        .frame(width: metrics.check)
        .accessibilityHidden(true)
    }
    .foregroundStyle(DesignTokens.color(.ink3, scheme: colorScheme))
    .padding(.horizontal, DesignTokens.Spacing.sm)
  }

  @ViewBuilder
  private func headerCell(_ header: String) -> some View {
    if header.hasPrefix("DIST"), let onToggleDistanceUnit {
      Button(action: onToggleDistanceUnit) {
        HStack(spacing: 2) {
          label(header)
          Image(systemName: "arrow.left.arrow.right")
            .font(.system(size: 8, weight: .bold))
        }
        .foregroundStyle(DesignTokens.color(.accent, scheme: colorScheme))
        .frame(minHeight: 28)
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityLabel("Switch distance unit from \(header)")
      .accessibilityIdentifier("header-distance-unit")
    } else {
      label(header)
    }
  }

  private func label(_ text: String) -> some View {
    Text(LocalizedStringKey(text))
      .font(DesignTokens.font(.columnHeader))
      .tracking(DesignTokens.labelTracking)
      .lineLimit(1)
      .minimumScaleFactor(0.7)
  }
}

/// At accessibility sizes, repeat the column label alongside each stacked value.
struct SetValueColumn<Content: View>: View {
  let title: String
  let stacked: Bool
  @ViewBuilder var content: Content
  @PaletteScheme private var colorScheme

  var body: some View {
    if stacked {
      VStack(alignment: .leading, spacing: DesignTokens.Spacing.xs) {
        Text(title)
          .font(DesignTokens.font(.columnHeader))
          .foregroundStyle(DesignTokens.color(.ink3, scheme: colorScheme))
          .accessibilityHidden(true)
        content
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    } else {
      content
    }
  }
}

/// The set-number cell: the number, or a W badge for a warm-up. Given menu items, it becomes
/// a tappable tile with a small chevron so set actions are visible, not hidden behind a gesture.
struct SetNumberCell<MenuItems: View>: View {
  let number: Int
  let warmup: Bool
  private let menuItems: MenuItems?
  @PaletteScheme private var colorScheme
  @ScaledMetric(relativeTo: .body) private var tile: CGFloat = 36
  @ScaledMetric(relativeTo: .body) private var target: CGFloat = 44

  init(number: Int, warmup: Bool, @ViewBuilder menu: () -> MenuItems) {
    self.number = number
    self.warmup = warmup
    self.menuItems = menu()
  }

  var body: some View {
    if let menuItems {
      Menu {
        menuItems
      } label: {
        menuLabel
      }
      .menuStyle(.button)
      .buttonStyle(.syntaxPressable)
      .accessibilityHint("Shows set actions")
      .accessibilityIdentifier("set-number-menu-\(number - 1)")
    } else {
      badge
    }
  }

  private var menuLabel: some View {
    HStack(spacing: 1) {
      badge
      Image(systemName: "chevron.down")
        .font(.system(size: 8, weight: .bold))
        .foregroundStyle(DesignTokens.color(.ink3, scheme: colorScheme))
        .accessibilityHidden(true)
    }
    .frame(width: tile, height: tile)
    .background(
      RoundedRectangle(cornerRadius: 8, style: .continuous)
        .fill(DesignTokens.color(.surface2, scheme: colorScheme))
    )
    .frame(minWidth: target, minHeight: target)
    .contentShape(Rectangle())
  }

  private var badge: some View {
    Text(warmup ? "W" : "\(number)")
      .font(DesignTokens.font(.label).monospacedDigit())
      .foregroundStyle(DesignTokens.color(warmup ? .yellow : .ink2, scheme: colorScheme))
      .accessibilityLabel(warmup ? "Warm-up set \(number)" : "Set \(number)")
  }
}

extension SetNumberCell where MenuItems == EmptyView {
  init(number: Int, warmup: Bool) {
    self.number = number
    self.warmup = warmup
    self.menuItems = nil
  }
}

/// A numeric field with a visible border and >= 44pt touch target, centred like a table cell.
struct SetValueFieldStyle: ViewModifier {
  let width: CGFloat?
  var focused = false
  @PaletteScheme private var colorScheme

  func body(content: Content) -> some View {
    let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
    let stroke = DesignTokens.color(focused ? .accent : .line, scheme: colorScheme)
    content
      .textFieldStyle(.plain)
      .font(.system(size: 19, weight: .bold).monospacedDigit())
      .multilineTextAlignment(.center)
      .foregroundStyle(DesignTokens.color(.ink1, scheme: colorScheme))
      .frame(width: width, height: 44)
      .frame(maxWidth: width == nil ? .infinity : nil, minHeight: 44)
      .background(shape.fill(DesignTokens.color(.surface2, scheme: colorScheme)))
      .overlay(shape.strokeBorder(stroke, lineWidth: focused ? 2 : 1))
      .onAppear { SelectAllOnEdit.install() }
  }
}

/// A read-only value in a value column: logged numbers in ink, planned ones muted.
struct SetValueText: View {
  let text: String
  let width: CGFloat?
  var muted = false
  @PaletteScheme private var colorScheme

  var body: some View {
    Text(text.isEmpty ? "—" : text)
      .font(DesignTokens.font(.numeric).weight(muted ? .regular : .semibold))
      .lineLimit(width == nil ? nil : 1)
      .minimumScaleFactor(0.6)
      .foregroundStyle(DesignTokens.color(muted ? .ink2 : .ink1, scheme: colorScheme))
      .frame(width: width)
  }
}

/// The trailing check: outlined while open, filled once the set is logged.
struct SetCheckLabel: View {
  let done: Bool
  let size: CGFloat
  var dimmed = false
  var expanded = false
  @PaletteScheme private var colorScheme
  @Environment(\.dynamicTypeSize) private var typeSize

  var body: some View {
    let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
    let tone = DesignTokens.color(.green, scheme: colorScheme)
    let boxWidth = expanded ? max(size, 44) : size
    let boxHeight = expanded ? max(size, 44) : (typeSize.isAccessibilitySize ? size : min(size, 32))
    Image(systemName: "checkmark")
      .font(.body.weight(.bold))
      .foregroundStyle(done ? DesignTokens.color(.onGreen, scheme: colorScheme) : inkColor)
      .frame(width: boxWidth, height: boxHeight)
      .background(shape.fill(done ? tone : DesignTokens.color(.surface2, scheme: colorScheme)))
      .overlay(shape.strokeBorder(done ? tone : DesignTokens.color(.line, scheme: colorScheme)))
      .opacity(dimmed ? 0.45 : 1)
      .frame(minWidth: max(size, 44), minHeight: 44)
      .contentShape(Rectangle())
  }

  private var inkColor: Color {
    DesignTokens.color(dimmed ? .ink3 : .ink2, scheme: colorScheme)
  }
}

/// Row tint: completed rows get a faint green wash, the open row a quiet surface.
enum SetRowTint {
  static func color(for state: FocusRowState, scheme: ColorScheme) -> Color {
    switch state {
    case .completed:
      DesignTokens.color(.green, scheme: scheme).opacity(scheme == .dark ? 0.1 : 0.08)
    case .current: DesignTokens.color(.accentWash, scheme: scheme)
    case .notStarted: .clear
    }
  }
}
