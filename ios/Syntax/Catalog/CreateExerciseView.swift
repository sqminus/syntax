import SwiftUI

struct CreateExerciseView: View {
  var onCreate: (String) -> Void
  private var edit: CustomExerciseEdit?
  private var onEdit: ((CatalogExercise) -> Void)?

  @PaletteScheme private var colorScheme
  @Environment(\.workoutVault) private var vault
  @State private var name: String
  @State private var kind: CustomExerciseKind = .compound
  @State private var primary: [String] = []
  @State private var secondary: [String] = []
  @State private var equipment: [String] = []
  @State private var saving = false
  @State private var error: String?

  init(name: String, onCreate: @escaping (String) -> Void) {
    self.onCreate = onCreate
    _name = State(initialValue: name)
  }

  init(edit: CustomExerciseEdit, onEdit: @escaping (CatalogExercise) -> Void) {
    self.edit = edit
    self.onEdit = onEdit
    onCreate = { _ in }
    _name = State(initialValue: edit.draft.name)
    _kind = State(initialValue: edit.draft.type)
    _primary = State(initialValue: edit.draft.primaryMuscles)
    _secondary = State(initialValue: edit.draft.secondaryMuscles)
    _equipment = State(initialValue: edit.draft.equipment)
  }

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 16) {
        nameField
        typePicker
        labeled("Primary muscles") {
          muscles("create-exercise-primary", selection: $primary)
        }
        DisclosureGroup("Secondary muscles") {
          muscles("create-exercise-secondary", selection: $secondary)
        }
        DisclosureGroup("Equipment") {
          tokens(
            "create-exercise-equipment", equipmentOptions, selection: $equipment)
        }
        if let error {
          Text(error)
            .font(DesignTokens.font(.label))
            .foregroundStyle(DesignTokens.color(.red, scheme: colorScheme))
        }
        createButton
      }
      .padding(20)
    }
    .background { DesignTokens.color(.surface0, scheme: colorScheme).ignoresSafeArea() }
    .navigationTitle(edit == nil ? "Create exercise" : "Edit exercise")
    .interactiveDismissDisabled(saving)
    .navigationBarTitleDisplayMode(.inline)
  }

  private var nameField: some View {
    labeled("Name") {
      TextField("Exercise name", text: $name)
        .textInputAutocapitalization(.words)
        .syntaxSearchField()
        .accessibilityIdentifier("create-exercise-name")
    }
  }

  private var typePicker: some View {
    labeled("Type") {
      LazyVGrid(columns: grid, alignment: .leading, spacing: 8) {
        ForEach(CustomExerciseKind.allCases, id: \.self) { item in
          choice(
            item.rawValue.capitalized, selected: kind == item,
            id: "create-exercise-type-\(item.rawValue)"
          ) { kind = item }
        }
      }
    }
  }

  private var createButton: some View {
    Button(edit == nil ? "Create" : "Save") { Task { await save() } }
      .buttonStyle(.syntaxPrimary(fullWidth: true))
      .disabled(saving || !canSave)
      .accessibilityIdentifier("create-exercise-save")
  }

  private var canSave: Bool {
    !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      && (!primary.isEmpty || (edit != nil && !secondary.isEmpty))
  }

  private var equipmentOptions: [String] {
    let standard = CustomExerciseTaxonomy.equipment
    return standard + (edit?.draft.equipment ?? []).filter { !standard.contains($0) }
  }

  private var grid: [GridItem] { [GridItem(.adaptive(minimum: 104), spacing: 8)] }

  private func labeled<Content: View>(
    _ title: String, @ViewBuilder content: () -> Content
  ) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      Text(title)
        .font(DesignTokens.font(.label))
        .foregroundStyle(DesignTokens.color(.ink2, scheme: colorScheme))
      content()
    }
  }

  private func muscles(_ prefix: String, selection: Binding<[String]>) -> some View {
    VStack(alignment: .leading, spacing: 10) {
      ForEach(CustomExerciseTaxonomy.regions, id: \.title) { region in
        VStack(alignment: .leading, spacing: 6) {
          Text(region.title)
            .font(DesignTokens.font(.label))
            .foregroundStyle(DesignTokens.color(.ink2, scheme: colorScheme))
          tokens(prefix, region.muscles, selection: selection)
        }
      }
    }
  }

  private func tokens(
    _ prefix: String, _ values: [String], selection: Binding<[String]>
  ) -> some View {
    LazyVGrid(columns: grid, alignment: .leading, spacing: 8) {
      ForEach(values, id: \.self) { token in
        choice(
          CustomExerciseTaxonomy.label(token),
          selected: selection.wrappedValue.contains(token),
          id: "\(prefix)-\(token)"
        ) { toggle(token, selection) }
      }
    }
  }

  private func choice(
    _ title: String, selected: Bool, id: String, action: @escaping () -> Void
  ) -> some View {
    Button(title, action: action)
      .buttonStyle(SyntaxChipStyle(isSelected: selected))
      .accessibilityIdentifier(id)
      .accessibilityAddTraits(selected ? .isSelected : [])
  }

  private func toggle(_ token: String, _ selection: Binding<[String]>) {
    var next = selection.wrappedValue
    if let index = next.firstIndex(of: token) {
      next.remove(at: index)
    } else {
      next.append(token)
    }
    selection.wrappedValue = next
  }

  private func save() async {
    let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
    guard let vault, canSave else {
      error = EditCopy.notSaved
      return
    }
    saving = true
    defer { saving = false }
    let draft = CustomExerciseDraft(
      name: trimmed, type: kind, primaryMuscles: primary, secondaryMuscles: secondary,
      equipment: equipment)
    if let edit {
      if let updated = await CustomExerciseStore.save(draft, over: edit, to: vault) {
        onEdit?(updated)
      } else {
        error =
          "Could not save. Use a unique name, or reopen the exercise to load its latest version."
      }
    } else if await CustomExerciseStore.save(draft, to: vault) {
      onCreate(trimmed)
    } else {
      error = EditCopy.notSaved
    }
  }
}
