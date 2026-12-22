import SwiftUI

struct LibraryView: View {
  let vaultURL: URL?
  let accessMessage: String?
  var openSettings: () -> Void = {}
  let workoutIndex: VaultWorkoutIndex

  @PaletteScheme private var colorScheme
  @Environment(\.scenePhase) private var scenePhase
  @Environment(\.workoutVault) private var vault
  @Environment(\.historyWorkoutActions) private var workoutActions
  @Environment(\.historyDelete) private var workoutDelete
  @State private var query = ""
  @State private var filter = LibraryFilter.all
  @State private var custom = LibraryCustomExercises()
  @State private var pendingDelete: String?
  @State private var showsCreator = false
  @State private var sections: [LibrarySection]?

  private var catalogQuery: LibraryCatalog.Query {
    LibraryCatalog.Query(
      custom: custom.exercises, text: query, filter: filter,
      loggedNames: filter == .logged ? workoutIndex.exercises.loggedNames : [])
  }

  var body: some View {
    let catalogQuery = catalogQuery
    VStack(spacing: 0) {
      filterStrip
      exerciseList
    }
    .syntaxScreenBackground(colorScheme)
    .modifier(HistoryProgressionWorkoutNavigation())
    .modifier(
      TabRootHeader(
        title: String(localized: "Exercises"),
        search: TabRootSearch(text: $query, prompt: String(localized: "Search exercises"))
      ) {
        HStack(spacing: DesignTokens.Spacing.sm) {
          if vaultURL != nil {
            Button {
              showsCreator = true
            } label: {
              Image(systemName: "plus")
                .foregroundStyle(.primary)
            }
            .tint(.primary)
            .accessibilityLabel("New exercise")
            .accessibilityIdentifier("library-new-exercise")
          }
          SettingsToolbarButton(id: "library-settings", action: openSettings)
        }
      }
    )
    .task(id: catalogQuery) {
      let updated = await LibraryCatalog.sections(for: catalogQuery)
      guard !Task.isCancelled else { return }
      sections = updated
    }
    .modifier(SnapshotAppearMarker(screen: .exercises, ready: sections != nil && vaultURL != nil))
    .task(id: vaultURL?.path) { await reload() }
    .onChange(of: scenePhase) { _, phase in
      guard phase == .active else { return }
      Task { await reload() }
    }
    .sheet(isPresented: $showsCreator) {
      NavigationStack {
        CreateExerciseView(name: query.trimmingCharacters(in: .whitespacesAndNewlines)) { _ in
          showsCreator = false
          Task { await reload() }
        }
        .toolbar {
          ToolbarItem(placement: .topBarLeading) {
            Button("Cancel") { showsCreator = false }
              .foregroundStyle(DesignTokens.color(.ink1, scheme: colorScheme))
          }
        }
      }
    }
    .confirmDeleteFlow(
      .exercise, pending: $pendingDelete, perform: { name in await deleteExercise(name) })
  }

  @ViewBuilder
  private var accessNotice: some View {
    if let accessMessage {
      Text(accessMessage)
        .font(DesignTokens.font(.body))
        .foregroundStyle(DesignTokens.color(.red, scheme: colorScheme))
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityAddTraits(.updatesFrequently)
        .accessibilityIdentifier("library-access")
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
    }
  }

  private var exerciseList: some View {
    List {
      accessNotice
      if sections?.isEmpty == true {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.sm) {
          Text("No exercises match.")
            .font(DesignTokens.font(.body))
            .foregroundStyle(DesignTokens.color(.ink2, scheme: colorScheme))
            .accessibilityIdentifier("library-empty")
          if vaultURL != nil {
            Button {
              showsCreator = true
            } label: {
              Label("New exercise", systemImage: "plus")
            }
            .buttonStyle(.syntaxSecondary(fullWidth: false))
            .accessibilityIdentifier("library-empty-new-exercise")
          }
        }
        .listRowBackground(Color.clear)
      }
      ForEach(sections ?? []) { section in
        if section.muscle.isEmpty {
          sectionRows(section)
        } else {
          Section {
            sectionRows(section)
          } header: {
            SyntaxSectionLabel(section.localizedTitle)
          }
        }
      }
    }
    .refreshable {
      await workoutIndex.refresh()
      await reload()
    }
    .listStyle(.plain)
    .listRowSeparatorTint(DesignTokens.color(.line, scheme: colorScheme))
    .scrollContentBackground(.hidden)
    .frame(
      maxWidth: UIDevice.current.userInterfaceIdiom == .pad ? TabContentColumn.maxWidth : .infinity,
      maxHeight: .infinity
    )
    .frame(maxWidth: .infinity)
  }

  private var filterStrip: some View {
    ScrollView(.horizontal, showsIndicators: false) {
      HStack(spacing: DesignTokens.Spacing.sm) {
        ForEach(LibraryFilter.options, id: \.self) { item in
          AddExerciseChip(title: item.localizedTitle, selected: filter == item) { filter = item }
            .accessibilityIdentifier("library-filter-\(item.title.lowercased())")
        }
      }
      .padding(.horizontal, DesignTokens.Spacing.lg)
      .padding(.vertical, DesignTokens.Spacing.xs)
    }
    .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
    .frame(
      maxWidth: UIDevice.current.userInterfaceIdiom == .pad ? TabContentColumn.maxWidth : .infinity)
  }

  private func sectionRows(_ section: LibrarySection) -> some View {
    ForEach(section.rows) { row in
      rowLink(row).listRowBackground(Color.clear)
    }
  }

  private func rowLink(_ row: LibraryRow) -> some View {
    NavigationLink {
      LibraryDetailView(
        row: row, history: workoutIndex.exercises, deleteExercise: detailDelete(row),
        onEdited: { Task { await reload() } }
      )
      .environment(\.workoutVault, vault)
      .environment(\.historyWorkoutActions, workoutActions)
      .environment(\.historyDelete, workoutDelete)
    } label: {
      LibraryExerciseRow(row: row, query: query)
    }
    .accessibilityIdentifier("library-row-\(row.exercise.name)")
    .contextMenu {
      if row.isCustom {
        Button(DeleteCopy.exercise.action, systemImage: "trash", role: .destructive) {
          ModalHandoff.afterMenu { pendingDelete = row.exercise.name }
        }
      }
    }
    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
      if row.isCustom {
        // WORKAROUND: A destructive role animates the row away before the confirmation answers.
        Button(DeleteCopy.exercise.action, systemImage: "trash") {
          ModalHandoff.afterMenu { pendingDelete = row.exercise.name }
        }
        .tint(DesignTokens.color(.red, scheme: colorScheme))
        .accessibilityIdentifier("library-swipe-delete-\(row.exercise.name)")
      }
    }
  }

  private func detailDelete(
    _ row: LibraryRow
  ) -> (@MainActor (String) async -> HistoryDeleteOutcome)? {
    guard row.isCustom else { return nil }
    return { name in await deleteExercise(name) }
  }

  private func deleteExercise(_ name: String) async -> HistoryDeleteOutcome {
    await custom.delete(name: name, vault: vault)
  }

  private func reload() async {
    await custom.load(from: vault)
  }
}
