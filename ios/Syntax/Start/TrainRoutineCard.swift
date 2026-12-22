import SwiftUI

struct TrainRoutineCard: View {
  let slug: String
  let revision: Int
  let start: (RoutineFile?) -> Void
  var loaded: (String) -> Void = { _ in }
  var delete: () -> Void = {}

  @PaletteScheme private var colorScheme
  @Environment(\.workoutVault) private var workoutVault
  @State private var preview = RoutinePreviewLoad.loading
  @State private var retryCount = 0
  @State private var showsPreview = false
  @State private var afterPreview: RoutinePreviewSheet.Choice?

  var body: some View {
    HStack(spacing: DesignTokens.Spacing.md) {
      Button {
        showsPreview = true
      } label: {
        summary.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityElement(children: .combine)
      .accessibilityHint("Shows the exercises")
      .accessibilityIdentifier("routine-\(slug)")
      .accessibilityAction(named: Text(DeleteCopy.routine.action), delete)
      .contextMenu {
        Button(DeleteCopy.routine.action, systemImage: "trash", role: .destructive) {
          ModalHandoff.afterMenu(delete)
        }
        .accessibilityIdentifier("routine-delete-\(slug)")
      }
      Button {
        start(routine)
      } label: {
        startPill
      }
      .buttonStyle(.syntaxPressable)
      .accessibilityLabel("Start \(title)")
      .accessibilityIdentifier("routine-start-\(slug)")
    }
    .syntaxCard(padding: DesignTokens.Spacing.lg)
    .task(id: [revision, retryCount]) {
      preview = .loading
      let reloaded = await load()
      guard !Task.isCancelled else { return }
      preview = reloaded.map(RoutinePreviewLoad.loaded) ?? .loadFailed
      loaded(slug)
    }
    .sheet(isPresented: $showsPreview, onDismiss: runAfterPreview) {
      RoutinePreviewSheet(
        title: title, preview: preview, retry: { retryCount += 1 }
      ) { choice in
        afterPreview = choice
        showsPreview = false
      }
    }
  }

  private var routine: RoutineFile? { preview.routine }
  private var title: String { RoutineCardText.title(slug: slug, routine: routine) }

  private var summary: some View {
    VStack(alignment: .leading, spacing: 4) {
      titleRow
      if let preview = RoutineCardText.preview(routine) {
        Text(preview)
          .font(DesignTokens.font(.label).weight(.regular))
          .foregroundStyle(DesignTokens.color(.ink2, scheme: colorScheme))
          .lineLimit(1)
      }
      if let names = routine?.exerciseNames, !names.isEmpty {
        ExerciseThumbnailStrip(names: names, maxCount: 4, size: 28)
          .padding(.vertical, 2)
      }
    }
  }

  /// Start and delete wait for the sheet to close; the workout cover and the
  /// confirmation cannot present over it.
  private func runAfterPreview() {
    let choice = afterPreview
    afterPreview = nil
    switch choice {
    case .start: start(routine)
    case .delete: delete()
    case nil: break
    }
  }

  private var titleRow: some View {
    HStack(spacing: DesignTokens.Spacing.sm) {
      if let category = ExerciseCategory.dominant(routine?.exerciseNames ?? []) {
        Circle()
          .fill(DesignTokens.color(category.color, scheme: colorScheme))
          .frame(width: 8, height: 8)
          .accessibilityHidden(true)
      }
      Text(title)
        .font(DesignTokens.font(.cardTitle))
        .foregroundStyle(DesignTokens.color(.ink1, scheme: colorScheme))
        .lineLimit(2)
    }
  }

  private var startPill: some View {
    Text("Start")
      .font(DesignTokens.font(.label))
      .foregroundStyle(DesignTokens.color(.accent, scheme: colorScheme))
      .padding(.horizontal, 14)
      .frame(minHeight: 32)
      .background(Capsule().fill(DesignTokens.color(.accentWash, scheme: colorScheme)))
      .frame(minHeight: 44)
      .contentShape(Rectangle())
  }

  private func load() async -> RoutineFile? {
    guard let workoutVault,
      case .data(let data, _) = await workoutVault.read(relativePath: "programs/\(slug).md"),
      let source = String(data: data, encoding: .utf8)
    else { return nil }
    let parsed = RoutineFile.parse(source)
    return parsed.title.isEmpty && parsed.exercises.isEmpty ? nil : parsed
  }
}

enum RoutineCardText {
  static func title(slug: String, routine: RoutineFile?) -> String {
    if let title = routine?.title, !title.isEmpty {
      return title
    }
    return humanized(slug)
  }

  static func preview(_ routine: RoutineFile?) -> String? {
    guard let names = routine?.exerciseNames, !names.isEmpty else { return nil }
    return names.joined(separator: " · ")
  }

  /// `sample-push` reads as "Sample Push" until the file's own title loads.
  static func humanized(_ slug: String) -> String {
    slug.split(whereSeparator: { $0 == "-" || $0 == "_" })
      .map { $0.prefix(1).uppercased() + $0.dropFirst() }
      .joined(separator: " ")
  }
}
