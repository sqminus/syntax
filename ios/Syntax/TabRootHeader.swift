import SwiftUI

/// Width of the centred column tab roots lay their content in on iPad.
enum TabContentColumn {
  static let maxWidth: CGFloat = 680
}

extension View {
  func tabContentColumn() -> some View {
    frame(maxWidth: TabContentColumn.maxWidth, alignment: .leading)
      .frame(maxWidth: .infinity)
      .padding(.horizontal, DesignTokens.Spacing.lg)
  }
}

/// Keep a screen's search non-nil while it has content: dropping it swaps the root view's identity.
struct TabRootSearch {
  var text: Binding<String>
  var prompt: String
}

/// A tab root's title, trailing control and search: native navigation bar on
/// iPhone, a row in the content column on iPad so it lines up with the cards.
struct TabRootHeader<Trailing: View>: ViewModifier {
  let title: String
  var search: TabRootSearch?
  var showsTrailing = true
  @ViewBuilder let trailing: () -> Trailing

  @PaletteScheme private var colorScheme

  // Not the size class: the iPad tab bar forces it to compact to keep the bottom bar.
  private var inColumn: Bool { UIDevice.current.userInterfaceIdiom == .pad }

  func body(content: Content) -> some View {
    searchable(content)
      .navigationTitle(title)
      .navigationBarTitleDisplayMode(inColumn ? .inline : .large)
      .toolbar(inColumn ? .hidden : .automatic, for: .navigationBar)
      .toolbar {
        if !inColumn && showsTrailing {
          ToolbarItem(placement: .topBarTrailing) { trailing() }
        }
      }
      .safeAreaInset(edge: .top, spacing: 0) {
        if inColumn { columnHeader }
      }
  }

  // A hidden navigation bar has nowhere to put `.searchable`, so iPad gets its own field.
  @ViewBuilder
  private func searchable(_ content: Content) -> some View {
    if let search, !inColumn {
      content.searchable(text: search.text, prompt: search.prompt)
    } else {
      content
    }
  }

  private var columnHeader: some View {
    VStack(alignment: .leading, spacing: DesignTokens.Spacing.md) {
      HStack(alignment: .center, spacing: DesignTokens.Spacing.md) {
        Text(title)
          .font(DesignTokens.font(.largeTitle))
          .foregroundStyle(DesignTokens.color(.ink1, scheme: colorScheme))
          .accessibilityAddTraits(.isHeader)
          .accessibilityIdentifier("tab-title-\(title)")
        Spacer(minLength: 0)
        if showsTrailing {
          trailing()
            .font(.title2)
            .frame(minWidth: 44, minHeight: 44, alignment: .trailing)
        }
      }
      if let search {
        HStack(spacing: DesignTokens.Spacing.sm) {
          Image(systemName: "magnifyingglass")
            .font(DesignTokens.font(.caption))
            .foregroundStyle(DesignTokens.color(.ink3, scheme: colorScheme))
            .accessibilityHidden(true)
          TextField(search.prompt, text: search.text)
            .submitLabel(.search)
          if !search.text.wrappedValue.isEmpty {
            Button {
              search.text.wrappedValue = ""
            } label: {
              Image(systemName: "xmark")
                .font(DesignTokens.font(.caption))
                .foregroundStyle(DesignTokens.color(.ink3, scheme: colorScheme))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Clear search")
          }
        }
        .syntaxSearchField()
      }
    }
    .tabContentColumn()
    .padding(.top, DesignTokens.Spacing.xl)
    .padding(.bottom, DesignTokens.Spacing.sm)
    .syntaxScreenBackground(colorScheme)
  }
}

/// Shared neutral-ink gear button placed in the trailing slot of every root tab.
struct SettingsToolbarButton: View {
  let id: String
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      Image(systemName: "gearshape")
        .foregroundStyle(.primary)
    }
    // The app tint is the palette accent; the gear stays neutral ink.
    .tint(.primary)
    .accessibilityLabel("Settings")
    .accessibilityIdentifier(id)
  }
}
