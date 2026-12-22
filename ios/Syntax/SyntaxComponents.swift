import SwiftUI

struct SyntaxCardStyle: ViewModifier {
  var padding: CGFloat = DesignTokens.Spacing.lg

  @PaletteScheme private var colorScheme

  func body(content: Content) -> some View {
    let shape = RoundedRectangle(cornerRadius: DesignTokens.radius(.card), style: .continuous)
    content
      .padding(padding)
      .frame(maxWidth: .infinity, alignment: .leading)
      .background(shape.fill(DesignTokens.color(.surface1, scheme: colorScheme)))
      .overlay(shape.strokeBorder(DesignTokens.color(.line, scheme: colorScheme), lineWidth: 0.5))
      // On pure black a shadow is invisible; white cards on grouped grey need the lift.
      .shadow(color: .black.opacity(colorScheme == .light ? 0.04 : 0), radius: 8, y: 2)
  }
}

/// Uppercase, tracked caption used above grouped content.
struct SyntaxSectionLabel: View {
  let text: String

  @PaletteScheme private var colorScheme

  init(_ text: String) {
    self.text = text
  }

  var body: some View {
    Text(text)
      .font(DesignTokens.font(.sectionLabel))
      .textCase(.uppercase)
      .tracking(DesignTokens.labelTracking)
      .foregroundStyle(DesignTokens.color(.ink2, scheme: colorScheme))
      .accessibilityAddTraits(.isHeader)
  }
}

struct SyntaxSearchFieldStyle: ViewModifier {
  @PaletteScheme private var colorScheme

  func body(content: Content) -> some View {
    content
      .textFieldStyle(.plain)
      .font(DesignTokens.font(.body))
      .foregroundStyle(DesignTokens.color(.ink1, scheme: colorScheme))
      .padding(.horizontal, DesignTokens.Spacing.md)
      .frame(minHeight: 44)
      .background(
        RoundedRectangle(cornerRadius: 12, style: .continuous)
          .fill(DesignTokens.color(.surface2, scheme: colorScheme))
      )
  }
}

extension View {
  func syntaxReadoutPill(_ scheme: ColorScheme) -> some View {
    background(.regularMaterial, in: Capsule())
      .overlay { Capsule().strokeBorder(DesignTokens.color(.line, scheme: scheme)) }
  }

  func syntaxAccentPill(_ scheme: ColorScheme) -> some View {
    background(DesignTokens.color(.accentWash, scheme: scheme), in: Capsule())
  }

  func syntaxSearchField() -> some View {
    modifier(SyntaxSearchFieldStyle())
  }

  func syntaxCard(padding: CGFloat = DesignTokens.Spacing.lg) -> some View {
    modifier(SyntaxCardStyle(padding: padding))
  }

  /// Puts a tab's root content on the palette's base surface.
  func syntaxScreenBackground(_ scheme: ColorScheme) -> some View {
    background { DesignTokens.color(.surface0, scheme: scheme).ignoresSafeArea() }
  }
}

struct SyntaxPrimaryButtonStyle: ButtonStyle {
  var fullWidth = false

  @PaletteScheme private var colorScheme
  @Environment(\.isEnabled) private var isEnabled

  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .font(DesignTokens.font(.body).weight(.bold))
      .foregroundStyle(DesignTokens.color(.onAccent, scheme: colorScheme))
      .padding(.horizontal, DesignTokens.Spacing.xl)
      .frame(maxWidth: fullWidth ? .infinity : nil, minHeight: 48)
      .background(
        RoundedRectangle(cornerRadius: 12, style: .continuous)
          .fill(DesignTokens.color(.accent, scheme: colorScheme))
      )
      .contentShape(Rectangle())
      .opacity(isEnabled ? (configuration.isPressed ? 0.8 : 1) : 0.4)
  }
}

struct SyntaxSecondaryButtonStyle: ButtonStyle {
  var fullWidth = false

  @PaletteScheme private var colorScheme
  @Environment(\.isEnabled) private var isEnabled

  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .font(DesignTokens.font(.body).weight(.semibold))
      .foregroundStyle(DesignTokens.color(.ink1, scheme: colorScheme))
      .padding(.horizontal, DesignTokens.Spacing.lg)
      .frame(maxWidth: fullWidth ? .infinity : nil, minHeight: 44)
      .background(
        RoundedRectangle(cornerRadius: 12, style: .continuous)
          .fill(DesignTokens.color(.surface2, scheme: colorScheme))
      )
      .contentShape(Rectangle())
      .opacity(isEnabled ? (configuration.isPressed ? 0.7 : 1) : 0.4)
  }
}

/// Filter chip: ink fill when selected, quiet surface otherwise.
struct SyntaxChipStyle: ButtonStyle {
  let isSelected: Bool

  @PaletteScheme private var colorScheme

  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .font(DesignTokens.font(.label))
      .foregroundStyle(DesignTokens.color(isSelected ? .onAccent : .ink2, scheme: colorScheme))
      .padding(.horizontal, DesignTokens.Spacing.md)
      .frame(minHeight: 36)
      .background(
        Capsule().fill(DesignTokens.color(isSelected ? .accent : .surface2, scheme: colorScheme))
      )
      .contentShape(Capsule())
      .opacity(configuration.isPressed ? 0.75 : 1)
  }
}

extension ButtonStyle where Self == SyntaxPrimaryButtonStyle {
  static var syntaxPrimary: SyntaxPrimaryButtonStyle { SyntaxPrimaryButtonStyle() }
  static func syntaxPrimary(fullWidth: Bool) -> SyntaxPrimaryButtonStyle {
    SyntaxPrimaryButtonStyle(fullWidth: fullWidth)
  }
}

extension ButtonStyle where Self == SyntaxSecondaryButtonStyle {
  static var syntaxSecondary: SyntaxSecondaryButtonStyle { SyntaxSecondaryButtonStyle() }
  static func syntaxSecondary(fullWidth: Bool) -> SyntaxSecondaryButtonStyle {
    SyntaxSecondaryButtonStyle(fullWidth: fullWidth)
  }
}

/// Self-drawn toolbar pill for Finish so iOS 26 never strips its fill or double-dims it.
struct SyntaxToolbarFinishButtonStyle: ButtonStyle {
  let enabled: Bool

  @PaletteScheme private var colorScheme

  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .font(DesignTokens.font(.label))
      .foregroundStyle(DesignTokens.color(enabled ? .onGreen : .ink2, scheme: colorScheme))
      .padding(.horizontal, DesignTokens.Spacing.md)
      .padding(.vertical, 6)
      .background(
        Capsule().fill(DesignTokens.color(enabled ? .green : .surface2, scheme: colorScheme))
      )
      .overlay {
        if !enabled {
          Capsule().strokeBorder(DesignTokens.color(.line, scheme: colorScheme), lineWidth: 1)
        }
      }
      .contentShape(Capsule())
      .opacity(enabled && configuration.isPressed ? 0.8 : 1)
  }
}

extension ButtonStyle where Self == SyntaxToolbarFinishButtonStyle {
  static func syntaxToolbarFinish(enabled: Bool) -> SyntaxToolbarFinishButtonStyle {
    SyntaxToolbarFinishButtonStyle(enabled: enabled)
  }
}

extension ButtonStyle where Self == SyntaxChipStyle {
  static func syntaxChip(selected: Bool) -> SyntaxChipStyle {
    SyntaxChipStyle(isSelected: selected)
  }
}

/// Duration · Sets · Volume tiles with the same rhythm as the workout summary.
struct SyntaxStatStrip: View {
  struct Item: Equatable, Identifiable {
    var label: String
    var value: String
    var valueLineLimit: Int? = 1
    var id: String { label }
  }

  let items: [Item]
  var accessibilityIdentifier: String? = nil

  @PaletteScheme private var colorScheme

  init(_ items: [Item], accessibilityIdentifier: String? = nil) {
    self.items = items
    self.accessibilityIdentifier = accessibilityIdentifier
  }

  init(tiles: [SummaryStats.Tile], accessibilityIdentifier: String? = nil) {
    self.init(
      tiles.map { Item(label: $0.label, value: $0.value) },
      accessibilityIdentifier: accessibilityIdentifier)
  }

  var body: some View {
    HStack(spacing: DesignTokens.Spacing.sm) {
      ForEach(items) { item in
        VStack(alignment: .leading, spacing: 2) {
          Text(item.value)
            .font(DesignTokens.font(.title).monospacedDigit())
            .foregroundStyle(DesignTokens.color(.ink1, scheme: colorScheme))
            .lineLimit(item.valueLineLimit)
            .minimumScaleFactor(0.6)
          Spacer(minLength: 0)
          Text(item.label)
            .font(DesignTokens.font(.caption))
            .foregroundStyle(DesignTokens.color(.ink2, scheme: colorScheme))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .syntaxCard(padding: DesignTokens.Spacing.md)
      }
    }
    .fixedSize(horizontal: false, vertical: true)
    .accessibilityElement(children: .combine)
    .accessibilityLabel(items.map { "\($0.value) \($0.label)" }.joined(separator: ", "))
    .accessibilityIdentifier(accessibilityIdentifier ?? "stat-strip")
  }
}

/// Compact icon-over-label button for visible quick-action rows.
struct SyntaxQuickActionButtonStyle: ButtonStyle {
  var tone: DesignTokens.ColorName = .ink1

  @PaletteScheme private var colorScheme
  @Environment(\.isEnabled) private var isEnabled

  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .labelStyle(.syntaxQuickAction)
      .font(DesignTokens.font(.caption).weight(.semibold))
      .foregroundStyle(DesignTokens.color(tone, scheme: colorScheme))
      .frame(maxWidth: .infinity, minHeight: 56)
      .background(
        RoundedRectangle(cornerRadius: 12, style: .continuous)
          .fill(DesignTokens.color(.surface2, scheme: colorScheme))
      )
      .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
      .opacity(isEnabled ? (configuration.isPressed ? 0.7 : 1) : 0.4)
  }
}

struct SyntaxQuickActionLabelStyle: LabelStyle {
  func makeBody(configuration: Configuration) -> some View {
    VStack(spacing: DesignTokens.Spacing.xs) {
      configuration.icon.font(.system(size: 17, weight: .semibold))
      configuration.title.lineLimit(1).minimumScaleFactor(0.75)
    }
    .padding(.horizontal, DesignTokens.Spacing.sm)
    .padding(.vertical, DesignTokens.Spacing.sm)
  }
}

extension LabelStyle where Self == SyntaxQuickActionLabelStyle {
  static var syntaxQuickAction: SyntaxQuickActionLabelStyle { SyntaxQuickActionLabelStyle() }
}

extension ButtonStyle where Self == SyntaxQuickActionButtonStyle {
  static var syntaxQuickAction: SyntaxQuickActionButtonStyle { SyntaxQuickActionButtonStyle() }
  static func syntaxQuickAction(tone: DesignTokens.ColorName) -> SyntaxQuickActionButtonStyle {
    SyntaxQuickActionButtonStyle(tone: tone)
  }
}

/// An evenly split row of quick actions, e.g. Repeat · Edit · Save Routine.
struct SyntaxActionBar<Content: View>: View {
  @ViewBuilder let content: Content

  init(@ViewBuilder content: () -> Content) {
    self.content = content()
  }

  var body: some View {
    HStack(spacing: DesignTokens.Spacing.sm) {
      content
    }
    .buttonStyle(.syntaxQuickAction)
    .fixedSize(horizontal: false, vertical: true)
  }
}

/// Plain inline control that dims and shrinks slightly while pressed, so small targets
/// such as set badges, checks and card pills still acknowledge the touch.
struct SyntaxPressableButtonStyle: ButtonStyle {
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .opacity(configuration.isPressed ? 0.6 : 1)
      .scaleEffect(configuration.isPressed && !reduceMotion ? 0.94 : 1)
      .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
  }
}

extension ButtonStyle where Self == SyntaxPressableButtonStyle {
  static var syntaxPressable: SyntaxPressableButtonStyle { SyntaxPressableButtonStyle() }
}
