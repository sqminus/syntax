import SwiftUI

extension AppPalette {
  /// Colors this palette replaces in the shared token table, as (dark, light).
  var overrides: [DesignTokens.ColorName: (String, String)] {
    switch self {
    case .monochrome:
      [
        .surface0: ("#000000", "#f2f2f7"),
        .surface1: ("#1c1c1e", "#ffffff"),
        .surface2: ("#2c2c2e", "#e5e5ea"),
        .accent: ("#ffffff", "#111111"),
        .onAccent: ("#000000", "#ffffff"),
        .green: ("#30d158", "#1d7a1e"),
      ]
    default: AppPalette.monochrome.overrides
    }
  }
}

/// The environment color scheme, plus a dependency on the chosen palette so a
/// palette change redraws every view that resolves tokens.
@propertyWrapper
struct PaletteScheme: DynamicProperty {
  @Environment(\.colorScheme) private var scheme
  @AppStorage(AppSettingsKey.palette) private var palette = AppPalette.fallback

  var wrappedValue: ColorScheme { scheme }
}
