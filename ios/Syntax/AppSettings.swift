import SwiftUI

enum AppSettingsKey {
  static let units = "settings.units"
  static let theme = "settings.theme"
  static let healthKit = "settings.healthKit"
  static let palette = "settings.palette"
}

enum WeightUnit: String, CaseIterable, Identifiable {
  case kilograms = "kg"
  case pounds = "lb"

  var id: String { rawValue }

  var mass: MassUnitSpec { self == .pounds ? .lbs : .kg }

  /// The unit a new exercise starts in before any set of it is logged.
  static func preferred(_ defaults: UserDefaults = .standard) -> WeightUnit {
    defaults.string(forKey: AppSettingsKey.units).flatMap(WeightUnit.init) ?? .kilograms
  }
}

enum AppTheme: String, CaseIterable, Identifiable {
  case system
  case light
  case dark

  var id: String { rawValue }

  var label: String {
    switch self {
    case .system: String(localized: "System")
    case .light: String(localized: "Light")
    case .dark: String(localized: "Dark")
    }
  }

  var colorScheme: ColorScheme? {
    switch self {
    case .system: nil
    case .light: .light
    case .dark: .dark
    }
  }
}

enum AppPalette: String, CaseIterable, Identifiable {
  case monochrome
  case warmPaper
  case contrast
  case slate

  var id: String { rawValue }

  var label: String {
    switch self {
    case .monochrome: "Mono"
    case .warmPaper: "Paper"
    case .contrast: "Contrast"
    case .slate: "Slate"
    }
  }

  static let fallback = AppPalette.monochrome

  static var current: AppPalette { stored() }

  static func stored(_ defaults: UserDefaults = .standard) -> AppPalette {
    defaults.string(forKey: AppSettingsKey.palette).flatMap(AppPalette.init(storedValue:))
      ?? fallback
  }

  /// Accepts the retired "volt" choice so an upgrade lands on its replacement.
  init?(storedValue: String) {
    if storedValue == "volt" {
      self = .contrast
      return
    }
    self.init(rawValue: storedValue)
  }

  /// Settings binds the raw value directly, so the retired name is rewritten once.
  static func migrateStoredChoice(_ defaults: UserDefaults = .standard) {
    guard let raw = defaults.string(forKey: AppSettingsKey.palette),
      AppPalette(rawValue: raw) == nil, let palette = AppPalette(storedValue: raw)
    else { return }
    defaults.set(palette.rawValue, forKey: AppSettingsKey.palette)
  }
}

enum RestChoice {
  static let seconds = [60, 90, 120, 180]

  static func label(_ seconds: Int) -> String {
    let minutes = seconds / 60
    let rest = seconds % 60
    if rest == 0 { return "\(minutes) min" }
    if minutes == 0 { return "\(rest) s" }
    return "\(minutes):\(String(format: "%02d", rest))"
  }
}

enum AppVersion {
  static var display: String {
    let info = Bundle.main.infoDictionary
    let version = info?["CFBundleShortVersionString"] as? String ?? "—"
    let build = info?["CFBundleVersion"] as? String
    guard let build, !build.isEmpty else { return version }
    return "\(version) (\(build))"
  }
}
