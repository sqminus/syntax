import SwiftUI
import UIKit

enum DesignTokens {
  enum ColorName: CaseIterable {
    case surface0
    case surface1
    case surface2
    case surface3
    case line
    case ink1
    case ink2
    case ink3
    case onAccent
    case onGreen
    case onRed
    case onSelected
    case accent
    case accentWash
    case selected
    case green
    case blue
    case red
    case yellow
    case heat0
    case heat1
    case heat2
    case heat3
    case heat4
    case catPush
    case catPull
    case catLegs
    case catCardio
    case catCore
  }

  enum FontRole: CaseIterable {
    case largeTitle
    case title
    case body
    case label
    case numeric
    case cardTitle
    case sectionLabel
    case numericLarge
    case columnHeader
    case caption
  }

  enum Radius {
    case control
    case card
  }

  enum Spacing {
    static let xs: CGFloat = 4
    static let sm: CGFloat = 8
    static let md: CGFloat = 12
    static let lg: CGFloat = 16
    static let xl: CGFloat = 24
    static let section: CGFloat = 28
  }

  /// Letter spacing for uppercase `sectionLabel` and `columnHeader` text.
  static let labelTracking: CGFloat = 0.6

  static func color(
    _ name: ColorName, scheme: ColorScheme, palette: AppPalette = AppPalette.current
  ) -> Color {
    let components = components(for: name, scheme: scheme, palette: palette)
    return Color(
      uiColor: UIColor(
        red: CGFloat(components.red) / 255,
        green: CGFloat(components.green) / 255,
        blue: CGFloat(components.blue) / 255,
        alpha: CGFloat(components.alpha)
      )
    )
  }

  static func font(_ role: FontRole) -> Font {
    switch role {
    case .largeTitle:
      .largeTitle.weight(.bold)
    case .title:
      .title.weight(.semibold)
    case .body:
      .body
    case .label:
      .subheadline.weight(.semibold)
    case .numeric:
      .body.monospacedDigit()
    case .cardTitle:
      .headline
    case .sectionLabel:
      .footnote.weight(.semibold)
    case .numericLarge:
      .largeTitle.weight(.semibold).monospacedDigit()
    case .columnHeader:
      .caption.weight(.semibold)
    case .caption:
      .caption
    }
  }

  // Reads the system button's corner radius. Callers do not substitute 2pt.
  @MainActor static func radius(_ role: Radius) -> CGFloat {
    switch role {
    case .control:
      controlCornerRadius
    case .card:
      16
    }
  }

  fileprivate struct RGBA {
    var red: UInt8
    var green: UInt8
    var blue: UInt8
    var alpha: Double
  }

  private static let baseTable: [ColorName: (String, String)] = [
    .surface0: ("#000000", "#f2f2f7"),
    .surface1: ("#1c1c1e", "#ffffff"),
    .surface2: ("#2c2c2e", "#e5e5ea"),
    .surface3: ("#3a3a3c", "#d1d1d6"),
    .line: ("rgba(255, 255, 255, 0.08)", "rgba(0, 0, 0, 0.06)"),
    .ink1: ("#ffffff", "#000000"),
    .ink2: ("#a1a1a6", "#5c5c60"),
    .ink3: ("#7c7c80", "#76767a"),
    .onGreen: ("#000000", "#ffffff"),
    .onRed: ("#000000", "#ffffff"),
    .onSelected: ("#000000", "#ffffff"),
    .selected: ("#bf5af2", "#af52de"),
    .green: ("#30d158", "#1d7a1e"),
    .blue: ("#0a84ff", "#007aff"),
    .red: ("#ff453a", "#c81e1e"),
    .yellow: ("#ffd60a", "#a15c00"),
    .heat0: ("#1c1c1e", "#e5e5ea"),
    .heat1: ("#183656", "#accaef"),
    .heat2: ("#13508f", "#73b0f5"),
    .heat3: ("#0e6ac7", "#3995fa"),
    .heat4: ("#0a84ff", "#007aff"),
  ]

  private static func components(
    for name: ColorName, scheme: ColorScheme, palette: AppPalette
  ) -> RGBA {
    if name == .accentWash {
      var accent = components(for: .accent, scheme: scheme, palette: palette)
      accent.alpha = scheme == .dark ? 0.15 : 0.1
      return accent
    }
    if let spec = palette.overrides[name] ?? baseTable[name] {
      return parse(scheme == .dark ? spec.0 : spec.1)
    }
    switch name {
    case .catPush: return components(for: .red, scheme: scheme, palette: palette)
    case .catPull: return components(for: .blue, scheme: scheme, palette: palette)
    case .catLegs: return components(for: .yellow, scheme: scheme, palette: palette)
    case .catCardio: return components(for: .green, scheme: scheme, palette: palette)
    case .catCore: return components(for: .selected, scheme: scheme, palette: palette)
    default: preconditionFailure("Missing palette entry for \(name)")
    }
  }

  private static func parse(_ text: String) -> RGBA {
    if text.hasPrefix("#") {
      let value = Int(text.dropFirst(), radix: 16) ?? 0
      return RGBA(
        red: UInt8((value >> 16) & 0xFF),
        green: UInt8((value >> 8) & 0xFF),
        blue: UInt8(value & 0xFF),
        alpha: 1
      )
    }

    let body = text.dropFirst("rgba(".count).dropLast()
    let parts = body.split(separator: ",").map {
      $0.trimmingCharacters(in: .whitespaces)
    }
    precondition(parts.count == 4, "Unreadable color \(text)")
    return RGBA(
      red: UInt8(parts[0]) ?? 0,
      green: UInt8(parts[1]) ?? 0,
      blue: UInt8(parts[2]) ?? 0,
      alpha: Double(parts[3]) ?? 1
    )
  }

  @MainActor private static let controlCornerRadius: CGFloat = {
    var configuration = UIButton.Configuration.borderedProminent()
    configuration.cornerStyle = .dynamic
    let button = UIButton(configuration: configuration)
    button.setTitle("Start workout", for: .normal)
    let host = UIView(frame: CGRect(x: 0, y: 0, width: 320, height: 160))
    button.translatesAutoresizingMaskIntoConstraints = false
    host.addSubview(button)
    NSLayoutConstraint.activate([
      button.centerXAnchor.constraint(equalTo: host.centerXAnchor),
      button.centerYAnchor.constraint(equalTo: host.centerYAnchor),
    ])
    host.layoutIfNeeded()
    return largestCornerRadius(in: button)
  }()

  @MainActor private static func largestCornerRadius(in view: UIView) -> CGFloat {
    var radius = view.layer.cornerRadius
    for subview in view.subviews {
      radius = max(radius, largestCornerRadius(in: subview))
    }
    return radius
  }
}
