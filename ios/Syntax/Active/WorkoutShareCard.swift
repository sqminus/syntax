import SwiftUI
import UIKit

/// The personal records a finished workout set, one display line per record.
enum SummaryRecords {
  static func lines(
    exercises: [ExerciseRecord], priorBests: [String: ExerciseBests], unit: WeightUnit
  ) -> [String] {
    let grouped = Dictionary(grouping: exercises) { ExerciseHistoryLookup.key($0.name) }
    return grouped.keys.sorted().flatMap { key -> [String] in
      guard let group = grouped[key], let name = group.first?.name else { return [] }
      let bests = priorBests[key] ?? priorBests[ExerciseHistoryLookup.canonicalKey(name)]
      return PersonalRecordCheck.bestRecords(in: group.flatMap(\.sets), against: bests)
        .map { "\(name) · \($0.display(unit: unit))" }
    }
  }
}

/// Everything the receipt card prints. Built once so the card never reads the environment.
struct WorkoutShareCardContent: Equatable {
  static let maxExercises = 6

  var title: String
  var date: String
  var tiles: [SummaryStats.Tile]
  var records: [String]
  var exercises: [String]
  var moreExercises: Int

  static func make(
    title: String, stats: SummaryStats, records: [String], date: Date? = .now
  ) -> WorkoutShareCardContent {
    let names = stats.exercises.map(\.name)
    return WorkoutShareCardContent(
      title: title.isEmpty ? "Workout" : title,
      date: date?.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).year())
        ?? HistoryCopy.noDate,
      tiles: stats.tiles,
      records: records,
      exercises: Array(names.prefix(maxExercises)),
      moreExercises: max(0, names.count - maxExercises)
    )
  }
}

/// A receipt-style card: hairline rules, a stat grid, records, then the exercise list.
struct WorkoutShareCardView: View {
  let content: WorkoutShareCardContent
  let scheme: ColorScheme
  var palette: AppPalette = .current

  static let width: CGFloat = 360

  var body: some View {
    VStack(alignment: .leading, spacing: 18) {
      header
      rule
      statGrid
      if !content.records.isEmpty {
        rule
        recordList
      }
      if !content.exercises.isEmpty {
        rule
        exerciseList
      }
      rule
      footer
    }
    .padding(24)
    .frame(width: Self.width, alignment: .leading)
    .background(color(.surface1))
  }

  private var header: some View {
    VStack(alignment: .leading, spacing: 6) {
      Text(content.date.uppercased())
        .font(.caption.weight(.semibold).monospacedDigit())
        .tracking(DesignTokens.labelTracking)
        .foregroundStyle(color(.ink2))
      Text(content.title)
        .font(.title.weight(.bold))
        .foregroundStyle(color(.ink1))
        .lineLimit(2)
        .fixedSize(horizontal: false, vertical: true)
    }
  }

  // WHY: A plain Grid, not a lazy one: ImageRenderer draws lazy containers empty.
  private var statGrid: some View {
    let rows = stride(from: 0, to: content.tiles.count, by: 2).map {
      Array(content.tiles[$0..<min($0 + 2, content.tiles.count)])
    }
    return Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 14) {
      ForEach(Array(rows.enumerated()), id: \.offset) { row in
        GridRow {
          ForEach(row.element, id: \.label) { tile in
            statTile(tile).frame(maxWidth: .infinity, alignment: .leading)
          }
        }
      }
    }
  }

  private func statTile(_ tile: SummaryStats.Tile) -> some View {
    VStack(alignment: .leading, spacing: 2) {
      label(tile.label)
      Text(tile.value)
        .font(.title3.weight(.semibold).monospacedDigit())
        .foregroundStyle(color(.ink1))
        .lineLimit(1)
        .minimumScaleFactor(0.7)
    }
  }

  private var recordList: some View {
    VStack(alignment: .leading, spacing: 6) {
      label(String(localized: "PRs"))
      ForEach(content.records, id: \.self) { record in
        HStack(alignment: .firstTextBaseline, spacing: 6) {
          Text("PR")
            .font(.caption2.weight(.bold))
            .foregroundStyle(color(.ink1))
            .padding(.horizontal, 4)
            .background(RoundedRectangle(cornerRadius: 3).fill(color(.yellow).opacity(0.35)))
          Text(record)
            .font(.subheadline.monospacedDigit())
            .foregroundStyle(color(.ink1))
        }
      }
    }
  }

  private var exerciseList: some View {
    VStack(alignment: .leading, spacing: 4) {
      label("Exercises")
      ForEach(Array(content.exercises.enumerated()), id: \.offset) { item in
        HStack(alignment: .firstTextBaseline, spacing: 8) {
          Text(String(format: "%02d", item.offset + 1))
            .font(.caption.monospacedDigit())
            .foregroundStyle(color(.ink3))
          Text(item.element)
            .font(.subheadline)
            .foregroundStyle(color(.ink1))
            .lineLimit(1)
        }
      }
      if content.moreExercises > 0 {
        Text("+ \(content.moreExercises) more")
          .font(.caption)
          .foregroundStyle(color(.ink2))
      }
    }
  }

  private var footer: some View {
    Text("syntax")
      .font(.system(.footnote, design: .monospaced).weight(.semibold))
      .foregroundStyle(color(.ink1))
  }

  private var rule: some View {
    Rectangle().fill(color(.line)).frame(height: 1)
  }

  private func label(_ text: String) -> some View {
    Text(text.uppercased())
      .font(.caption2.weight(.semibold))
      .tracking(DesignTokens.labelTracking)
      .foregroundStyle(color(.ink2))
  }

  private func color(_ name: DesignTokens.ColorName) -> Color {
    DesignTokens.color(name, scheme: scheme, palette: palette)
  }
}

enum WorkoutShareCardRenderer {
  /// Fixed Dynamic Type so the shared image looks the same from every phone.
  @MainActor
  static func image(
    _ content: WorkoutShareCardContent, scheme: ColorScheme, scale: CGFloat = 3
  ) -> UIImage? {
    let card = WorkoutShareCardView(content: content, scheme: scheme)
      .environment(\.colorScheme, scheme)
      .environment(\.dynamicTypeSize, .large)
    let renderer = ImageRenderer(content: card)
    renderer.scale = scale
    renderer.isOpaque = true
    return renderer.uiImage
  }
}

/// The system share sheet for an already rendered image; nothing is uploaded by the app.
struct ShareImageItem: Identifiable {
  let id = UUID()
  let image: UIImage
}

struct ActivityShareSheet: UIViewControllerRepresentable {
  let items: [Any]

  func makeUIViewController(context: Context) -> UIActivityViewController {
    UIActivityViewController(activityItems: items, applicationActivities: nil)
  }

  func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
