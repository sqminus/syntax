import SwiftUI
import UIKit

/// Rows that make the vault usable by an AI coach: status, the MCP config and `coach.md`.
struct SettingsVaultAIRows: View {
  let vaultURL: URL?
  let inspectionState: VaultInspectionState

  @PaletteScheme private var colorScheme
  @Environment(\.workoutVault) private var vault
  @State private var copied = false
  @State private var editingCoach = false

  var body: some View {
    Group {
      status
      copyConfig
      if let vault, vaultURL != nil {
        Button {
          editingCoach = true
        } label: {
          rowLabel("Coach notes", symbol: "chevron.right")
        }
        .accessibilityIdentifier("settings-coach")
        .sheet(isPresented: $editingCoach) {
          CoachFileSheet(file: CoachFile(vault: vault))
        }
      }
    }
    .listRowBackground(DesignTokens.color(.surface1, scheme: colorScheme))
  }

  private var status: some View {
    HStack {
      Text("Workouts")
        .font(DesignTokens.font(.body))
        .foregroundStyle(DesignTokens.color(.ink1, scheme: colorScheme))
      Spacer()
      Text(VaultAIText.workoutCount(inspectionState))
        .font(DesignTokens.font(.numeric))
        .foregroundStyle(DesignTokens.color(.ink2, scheme: colorScheme))
    }
    .accessibilityElement(children: .combine)
    .accessibilityIdentifier("settings-vault-count")
  }

  private var copyConfig: some View {
    Button {
      UIPasteboard.general.string = McpConfigSnippet.make(vaultURL: vaultURL)
      copied = true
    } label: {
      rowLabel(
        copied ? "Copied MCP config" : "Copy MCP config",
        symbol: copied ? "checkmark" : "doc.on.doc",
        detail: copied ? McpConfigSnippet.copyHint(vaultURL: vaultURL) : nil)
    }
    .sensoryFeedback(.success, trigger: copied) { _, now in now }
    .task(id: copied) {
      guard copied else { return }
      try? await Task.sleep(for: .seconds(6))
      copied = false
    }
    .accessibilityHint("Copies the syntax mcp server setup for this vault")
    .accessibilityIdentifier("settings-copy-mcp")
  }

  private func rowLabel(_ title: String, symbol: String, detail: String? = nil) -> some View {
    HStack {
      VStack(alignment: .leading, spacing: 2) {
        Text(title)
          .font(DesignTokens.font(.body))
          .foregroundStyle(DesignTokens.color(.accent, scheme: colorScheme))
        if let detail {
          Text(detail)
            .font(DesignTokens.font(.caption))
            .foregroundStyle(DesignTokens.color(.ink2, scheme: colorScheme))
        }
      }
      Spacer()
      Image(systemName: symbol)
        .font(.footnote.weight(.semibold))
        .foregroundStyle(DesignTokens.color(.ink3, scheme: colorScheme))
        .accessibilityHidden(true)
    }
  }
}

enum VaultAIText {
  static func workoutCount(_ state: VaultInspectionState) -> String {
    switch state {
    case .ready(let summary): "\(summary.workoutCount)"
    case .scanning: "Counting…"
    case .idle, .failed: "—"
    }
  }
}

/// A plain editor for `coach.md`. Saving never overwrites a version changed elsewhere.
struct CoachFileSheet: View {
  let file: CoachFile

  @PaletteScheme private var colorScheme
  @Environment(\.dismiss) private var dismiss
  @State private var loaded: CoachFile.Loaded?
  @State private var text = ""
  @State private var initialText = ""
  @State private var saving = false
  @State private var problem: String?
  @State private var conflicted = false
  @State private var confirmation: Confirmation?

  private enum Confirmation {
    case discard
    case reload

    var title: String {
      switch self {
      case .discard: "Discard changes?"
      case .reload: "Discard edits and reload?"
      }
    }
  }

  private var isDirty: Bool {
    guard let loaded, loaded != .unavailable else { return false }
    return text != initialText
  }

  var body: some View {
    NavigationStack {
      editor
        .syntaxScreenBackground(colorScheme)
        .navigationTitle(CoachFile.relativePath)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { toolbar }
        .safeAreaInset(edge: .bottom) { footer }
    }
    .interactiveDismissDisabled(isDirty)
    .confirmationDialog(
      confirmation?.title ?? "",
      isPresented: Binding(get: { confirmation != nil }, set: { if !$0 { confirmation = nil } }),
      titleVisibility: .visible,
      presenting: confirmation
    ) { shown in
      switch shown {
      case .discard:
        Button("Discard", role: .destructive) { dismiss() }
      case .reload:
        Button("Reload", role: .destructive) { Task { await load() } }
      }
      Button("Keep editing", role: .cancel) {}
    }
    .task { await load() }
    .accessibilityIdentifier("coach-sheet")
  }

  @ViewBuilder
  private var editor: some View {
    switch loaded {
    case nil:
      ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
    case .unavailable:
      Text("coach.md can't be read from this vault right now.")
        .font(DesignTokens.font(.body))
        .foregroundStyle(DesignTokens.color(.ink2, scheme: colorScheme))
        .padding(DesignTokens.Spacing.lg)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    case .existing, .missing:
      TextEditor(text: $text)
        .font(.system(.body, design: .monospaced))
        .foregroundStyle(DesignTokens.color(.ink1, scheme: colorScheme))
        .scrollContentBackground(.hidden)
        .padding(.horizontal, DesignTokens.Spacing.md)
        .accessibilityIdentifier("coach-editor")
    }
  }

  @ToolbarContentBuilder
  private var toolbar: some ToolbarContent {
    ToolbarItem(placement: .topBarLeading) {
      Button("Cancel") {
        if isDirty {
          confirmation = .discard
        } else {
          dismiss()
        }
      }
      .foregroundStyle(DesignTokens.color(.ink1, scheme: colorScheme))
    }
    ToolbarItem(placement: .topBarTrailing) {
      Button(loaded == .missing ? "Create" : "Save") { Task { await save() } }
        .font(DesignTokens.font(.label))
        .foregroundStyle(DesignTokens.color(.accent, scheme: colorScheme))
        .disabled(saving || conflicted || loaded == nil || loaded == .unavailable)
        .accessibilityIdentifier("coach-save")
    }
  }

  @ViewBuilder
  private var footer: some View {
    if let problem {
      HStack {
        Text(problem)
          .font(DesignTokens.font(.caption))
          .foregroundStyle(DesignTokens.color(.red, scheme: colorScheme))
        if conflicted {
          Button("Reload") { confirmation = .reload }
            .buttonStyle(.syntaxSecondary(fullWidth: false))
            .disabled(saving)
            .accessibilityIdentifier("coach-reload")
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(DesignTokens.Spacing.md)
      .background(DesignTokens.color(.surface1, scheme: colorScheme))
      .accessibilityIdentifier("coach-status")
    }
  }

  private func load() async {
    saving = true
    defer { saving = false }
    let result = await file.load()
    if result == .unavailable, loaded != nil {
      problem = "Could not reload coach.md. Your edits are still here."
      return
    }
    conflicted = false
    problem = nil
    switch result {
    case .existing(let contents, _): text = contents
    case .missing: text = CoachFile.template
    case .unavailable: break
    }
    initialText = text
    loaded = result
  }

  private func save() async {
    guard let loaded else { return }
    saving = true
    defer { saving = false }
    switch await file.write(text, over: loaded) {
    case .saved:
      dismiss()
    case .conflict:
      conflicted = true
      problem = "coach.md changed elsewhere."
    case .failed:
      problem = "Could not save coach.md."
    }
  }
}
