import SwiftUI

enum LegalLinks {
  static let privacy = URL(string: "https://syntax.fitness/privacy.html")
  static let terms = URL(string: "https://syntax.fitness/terms.html")
  static let support = URL(string: "https://syntax.fitness/support.html")
}

/// Privacy Policy and Terms of Use, shown wherever a purchase can start.
struct LegalLinksRow: View {
  @PaletteScheme private var colorScheme

  var body: some View {
    ViewThatFits(in: .horizontal) {
      HStack(spacing: DesignTokens.Spacing.md) { links }
      VStack(alignment: .leading, spacing: DesignTokens.Spacing.md) { links }
    }
    .font(DesignTokens.font(.caption))
  }

  @ViewBuilder
  private var links: some View {
    link("Privacy Policy", LegalLinks.privacy, id: "legal-privacy")
    link("Terms of Use", LegalLinks.terms, id: "legal-terms")
    link("Support", LegalLinks.support, id: "legal-support")
  }

  @ViewBuilder
  private func link(_ title: String, _ url: URL?, id: String) -> some View {
    if let url {
      Link(title, destination: url)
        .buttonStyle(.borderless)
        .foregroundStyle(DesignTokens.color(.accent, scheme: colorScheme))
        .accessibilityIdentifier(id)
    }
  }
}
