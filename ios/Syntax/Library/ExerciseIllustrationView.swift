import SwiftUI
import UIKit

/// Names the bundled workout-guide line art for a catalog exercise.
enum ExerciseIllustration {
  static let frameCount = 3
  static let attribution = "Exercise illustrations: Everkinetic / Bryl Lim (CC BY-SA 4.0)"
  static let licenseURL = URL(string: "https://creativecommons.org/licenses/by-sa/4.0/")

  static func assetName(slug: String, frame: Int) -> String {
    "ex-\(slug)-\(frame)"
  }

  static func frames(for exercise: CatalogExercise) -> [String] {
    poses(for: exercise).map(\.name)
  }

  static func thumbnailImage(for exercise: CatalogExercise) -> UIImage? {
    thumbnailAssetName(for: exercise).flatMap(loadImage)
  }

  private static func thumbnailAssetName(for exercise: CatalogExercise) -> String? {
    guard let slug = exercise.illustration, !slug.isEmpty else { return nil }
    return assetName(slug: slug, frame: 1)
  }

  private static func loadImage(_ name: String) -> UIImage? {
    guard let image = UIImage(named: name), image.size.width > 0, image.size.height > 0
    else { return nil }
    return image
  }

  static func poses(for exercise: CatalogExercise) -> [(name: String, image: UIImage)] {
    guard let slug = exercise.illustration, !slug.isEmpty else { return [] }
    let poses = (1...frameCount).compactMap { frame -> (String, UIImage)? in
      let name = assetName(slug: slug, frame: frame)
      guard let image = loadImage(name) else { return nil }
      return (name, image)
    }
    return poses.count == frameCount ? poses : []
  }
}

/// The artwork is white line art; template rendering tints it per scheme so it stays visible
/// on light backgrounds without editing the licensed files.
struct ExerciseIllustrationView: View {
  let image: UIImage
  var cornerRadius: CGFloat = DesignTokens.radius(.control)
  var inset: CGFloat = 4

  @PaletteScheme private var colorScheme

  var body: some View {
    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
      .fill(DesignTokens.color(.surface2, scheme: colorScheme))
      .overlay {
        Image(uiImage: image)
          .renderingMode(.template)
          .resizable()
          .interpolation(.high)
          .scaledToFit()
          .foregroundStyle(DesignTokens.color(.ink1, scheme: colorScheme))
          .padding(inset)
      }
      .accessibilityHidden(true)
  }
}

extension ExerciseIllustration {
  /// The catalog entry a logged or typed name refers to; tolerant of case, plurals and hyphens.
  static func exercise(named name: String, custom: ExerciseNameIndex? = nil) -> CatalogExercise? {
    ExerciseCatalog.bundledNames.entry(named: name, fallback: custom)
  }

  static func thumbnailAsset(named name: String) -> String? {
    guard let exercise = exercise(named: name), let asset = thumbnailAssetName(for: exercise),
      loadImage(asset) != nil
    else { return nil }
    return asset
  }
}

/// Row thumbnail: first pose, muscle map, or a quiet equipment icon.
struct ExerciseThumbnail: View {
  let exercise: CatalogExercise?
  var size: CGFloat

  @PaletteScheme private var colorScheme

  init(exercise: CatalogExercise?, size: CGFloat = 44) {
    self.exercise = exercise
    self.size = size
  }

  /// Looks a vault name up in the catalog; custom names get a quiet dumbbell.
  init(name: String, size: CGFloat = 40) {
    self.exercise = ExerciseIllustration.exercise(named: name)
    self.size = size
  }

  var body: some View {
    Group {
      if let exercise, let image = ExerciseIllustration.thumbnailImage(for: exercise) {
        ExerciseIllustrationView(
          image: image, cornerRadius: cornerRadius, inset: max(2, size * 0.07))
      } else {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
          .fill(DesignTokens.color(.surface2, scheme: colorScheme))
          .overlay { fallback }
      }
    }
    .frame(width: size, height: size)
    .accessibilityHidden(true)
  }

  private var cornerRadius: CGFloat { size >= 36 ? 10 : 7 }

  @ViewBuilder
  private var fallback: some View {
    if let exercise, !exercise.primaryMuscles.isEmpty || !exercise.secondaryMuscles.isEmpty {
      MuscleMapView(
        primaryMuscles: exercise.primaryMuscles, secondaryMuscles: exercise.secondaryMuscles,
        compact: true
      )
      .padding(2)
    } else {
      Image(systemName: "dumbbell")
        .font(.system(size: size * 0.42, weight: .semibold))
        .foregroundStyle(DesignTokens.color(.ink3, scheme: colorScheme))
    }
  }
}

/// Compact row of exercise thumbnails with a `+N` count for the rest.
struct ExerciseThumbnailStrip: View {
  let names: [String]
  var maxCount: Int = 4
  var size: CGFloat = 28

  @PaletteScheme private var colorScheme

  var body: some View {
    let layout = Layout(names: names, maxCount: maxCount)
    HStack(spacing: DesignTokens.Spacing.xs) {
      ForEach(layout.visible, id: \.self) { name in
        ExerciseThumbnail(name: name, size: size)
      }
      if layout.overflow > 0 {
        Text("+\(layout.overflow)")
          .font(DesignTokens.font(.caption).weight(.semibold).monospacedDigit())
          .foregroundStyle(DesignTokens.color(.ink2, scheme: colorScheme))
          .frame(minWidth: size, minHeight: size)
          .background(
            RoundedRectangle(cornerRadius: size >= 36 ? 10 : 7, style: .continuous)
              .fill(DesignTokens.color(.surface2, scheme: colorScheme))
          )
      }
    }
    .accessibilityHidden(true)
  }

  /// Which names get a thumbnail; repeats of one exercise show once.
  struct Layout: Equatable {
    var visible: [String]
    var overflow: Int

    init(names: [String], maxCount: Int) {
      var seen = Set<String>()
      let unique = names.filter { name in
        let key = ExerciseNameResolver.key(name)
        return !key.isEmpty && seen.insert(key).inserted
      }
      let shown = min(max(0, maxCount), unique.count)
      visible = Array(unique.prefix(shown))
      overflow = unique.count - shown
    }
  }
}
