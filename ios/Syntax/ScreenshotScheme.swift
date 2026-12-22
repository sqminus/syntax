import SwiftUI

enum ScreenshotScheme {
  static var preferred: ColorScheme? {
    let arguments = ProcessInfo.processInfo.arguments
    guard let index = arguments.firstIndex(of: "-SYNTAX_COLOR_SCHEME") else {
      return nil
    }
    let next = index + 1
    guard next < arguments.count else { return nil }
    if arguments[next] == "dark" {
      return .dark
    }
    if arguments[next] == "light" {
      return .light
    }
    return nil
  }
}

struct RootColorSchemeMarker: ViewModifier {
  @PaletteScheme private var colorScheme

  func body(content: Content) -> some View {
    content
      .accessibilityElement(children: .contain)
      .accessibilityIdentifier("syntax-root")
      .accessibilityValue(colorScheme == .dark ? "dark" : "light")
  }
}
