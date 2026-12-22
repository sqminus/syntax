import SwiftUI

/// Picks exercises for the session. Adding collects a selection for one batch;
/// replacing picks the single tapped name.
struct AddExerciseSheet: View {
  @Binding var query: String
  var replacing: String? = nil
  var pick: ([String]) -> Void

  @PaletteScheme private var colorScheme
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.dismiss) private var dismiss
  @Environment(\.workoutVault) private var vault
  @Environment(ExerciseHistoryIndex.self) private var history: ExerciseHistoryIndex?
  @State private var filter = AddExerciseFilter.all
  @State private var custom: [CatalogExercise] = []
  @State private var selection: [String] = []
  @FocusState private var searching: Bool

  private var catalog: [CatalogExercise] {
    CatalogSearch.merged(ExerciseCatalog.bundled, with: custom)
  }

  private var results: [CatalogExercise] {
    filter.results(in: catalog, query: query)
  }

  private var batches: Bool { replacing == nil }

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.md) {
          searchField
            .padding(.horizontal, DesignTokens.Spacing.lg)
          chips
          LazyVStack(alignment: .leading, spacing: DesignTokens.Spacing.md) {
            matches
            customEntry
          }
          .padding(.horizontal, DesignTokens.Spacing.lg)
        }
        .padding(.vertical, DesignTokens.Spacing.lg)
      }
      .scrollDismissesKeyboard(.interactively)
      .safeAreaInset(edge: .bottom, spacing: 0) {
        VStack(spacing: 0) { confirmBar }
          .animation(reduceMotion ? nil : .snappy, value: selection.isEmpty)
      }
      .sensoryFeedback(.selection, trigger: selection.count)
      .background {
        DesignTokens.color(.surface0, scheme: colorScheme).ignoresSafeArea()
      }
      .navigationTitle(
        replacing == nil ? String(localized: "Add exercise") : String(localized: "Replace exercise")
      )
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .topBarLeading) {
          Button("Cancel") { dismiss() }
            .foregroundStyle(DesignTokens.color(.ink1, scheme: colorScheme))
            .tint(DesignTokens.color(.ink1, scheme: colorScheme))
            .accessibilityIdentifier("add-exercise-cancel")
        }
      }
      .task {
        if SnapshotLaunch.screen == nil { searching = true }
        custom = await CustomExerciseStore.load(from: vault)
      }
    }
    .presentationDragIndicator(.visible)
  }

  private var searchField: some View {
    HStack(spacing: DesignTokens.Spacing.sm) {
      Image(systemName: "magnifyingglass")
        .foregroundStyle(DesignTokens.color(.ink2, scheme: colorScheme))
        .accessibilityHidden(true)
      TextField("Search or type a name", text: $query)
        .textFieldStyle(.plain)
        .font(DesignTokens.font(.body))
        .foregroundStyle(DesignTokens.color(.ink1, scheme: colorScheme))
        .textInputAutocapitalization(.words)
        .focused($searching)
        .accessibilityIdentifier("add-exercise-search")
      if !query.isEmpty {
        clearButton
      }
    }
    .padding(.horizontal, DesignTokens.Spacing.md)
    .frame(minHeight: 44)
    .background(
      RoundedRectangle(cornerRadius: 12, style: .continuous)
        .fill(DesignTokens.color(.surface2, scheme: colorScheme))
    )
  }

  private var clearButton: some View {
    Button {
      query = ""
    } label: {
      Image(systemName: "xmark.circle.fill")
        .foregroundStyle(DesignTokens.color(.ink2, scheme: colorScheme))
    }
    .buttonStyle(.plain)
    .accessibilityLabel("Clear search")
    .accessibilityIdentifier("add-exercise-clear")
  }

  private var chips: some View {
    ScrollView(.horizontal, showsIndicators: false) {
      HStack(spacing: DesignTokens.Spacing.sm) {
        ForEach(AddExerciseFilter.shown, id: \.self) { item in
          AddExerciseChip(title: item.localizedTitle, selected: filter == item) {
            searching = false
            filter = item
          }
          .accessibilityIdentifier("add-exercise-chip-\(item.title.lowercased())")
        }
      }
      .padding(.horizontal, DesignTokens.Spacing.lg)
    }
  }

  @ViewBuilder
  private var matches: some View {
    if let grouped {
      if !grouped.similar.isEmpty {
        sectionTitle("Similar")
        exerciseList(grouped.similar)
      }
      exerciseList(grouped.rest)
    } else {
      exerciseList(results)
    }
  }

  private var grouped: SimilarCatalog.Groups? {
    SimilarCatalog.shown(replacing: replacing, query: query, listed: results, catalog: catalog)
  }

  private func sectionTitle(_ title: String) -> some View {
    Text(LocalizedStringKey(title))
      .font(DesignTokens.font(.label))
      .foregroundStyle(DesignTokens.color(.ink2, scheme: colorScheme))
      .accessibilityIdentifier("add-exercise-\(title.lowercased())")
  }

  private func exerciseList(_ exercises: [CatalogExercise]) -> some View {
    ForEach(exercises, id: \.name) { exercise in
      AddExerciseRow(
        exercise: exercise, query: query,
        selected: batches ? selection.contains(exercise.name) : nil
      ) {
        choose(exercise.name)
      }
    }
  }

  private func choose(_ name: String) {
    guard batches else { return pick([name]) }
    if let found = selection.firstIndex(of: name) {
      selection.remove(at: found)
    } else {
      selection.append(name)
      if !query.isEmpty { query = "" }
    }
  }

  @ViewBuilder
  private var confirmBar: some View {
    if batches && !selection.isEmpty {
      Button {
        pick(selection)
      } label: {
        Text(AddExerciseCopy.confirm(selection.count))
      }
      .buttonStyle(.syntaxPrimary(fullWidth: true))
      .accessibilityIdentifier("add-exercise-confirm")
      .padding(.horizontal, 20)
      .padding(.vertical, DesignTokens.Spacing.sm)
      .background(.bar)
      .transition(.move(edge: .bottom).combined(with: .opacity))
    }
  }

  @ViewBuilder
  private var customEntry: some View {
    switch typedOffer {
    case .use(let name):
      typedButton(name).accessibilityIdentifier("add-exercise-used")
    case .create(let name):
      typedButton(name).accessibilityIdentifier("add-exercise-custom")
    case nil:
      EmptyView()
    }
  }

  /// A typed name joins whatever is already selected in the same batch.
  private func typedButton(_ name: String) -> some View {
    Button("Add '\(name)'") {
      pick(selection.filter { $0 != name } + [name])
    }
    .buttonStyle(.syntaxSecondary(fullWidth: true))
  }

  private var typedOffer: TypedExercise? {
    TypedExercise.offer(
      for: query, vaultNames: history?.usedNames ?? [], catalog: catalog, listed: results)
  }
}

enum AddExerciseCopy {
  static func confirm(_ count: Int) -> String {
    count == 1 ? String(localized: "Add exercise") : String(localized: "Add \(count) exercises")
  }
}
