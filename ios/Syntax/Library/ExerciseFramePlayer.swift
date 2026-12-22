import Combine
import SwiftUI
import UIKit

/// Hero card that steps through an exercise's poses, by hand or on a loop.
private struct ExerciseFramePlayer: View {
  let frames: [UIImage]

  private var current: Int { frames.indices.contains(selected) ? selected : 0 }

  @PaletteScheme private var colorScheme
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var selected = 0
  @State private var isPlaying = false

  private let ticker = Timer.publish(every: 0.9, on: .main, in: .common).autoconnect()

  var body: some View {
    VStack(spacing: DesignTokens.Spacing.md) {
      ExerciseIllustrationView(
        image: frames[current], cornerRadius: DesignTokens.radius(.card), inset: 16
      )
      .aspectRatio(1, contentMode: .fit)
      .frame(maxWidth: 360)
      .frame(maxWidth: .infinity)
      .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: selected)
      controls
    }
    .syntaxCard()
    .onReceive(ticker) { _ in
      guard isPlaying else { return }
      selected = (current + 1) % frames.count
    }
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier("library-illustration")
  }

  private var controls: some View {
    HStack(spacing: DesignTokens.Spacing.sm) {
      ForEach(frames.indices, id: \.self) { index in
        frameButton(index)
      }
      Spacer(minLength: 0)
      Button {
        isPlaying.toggle()
      } label: {
        Image(systemName: isPlaying ? "pause.fill" : "play.fill")
          .font(.system(size: 15, weight: .semibold))
          .frame(width: 44, height: 44)
          .foregroundStyle(DesignTokens.color(.onAccent, scheme: colorScheme))
          .background(Circle().fill(DesignTokens.color(.accent, scheme: colorScheme)))
      }
      .buttonStyle(.plain)
      .accessibilityLabel(isPlaying ? String(localized: "Pause") : String(localized: "Play"))
      .accessibilityIdentifier("library-illustration-play")
    }
  }

  private func frameButton(_ index: Int) -> some View {
    let isSelected = index == current
    return Button {
      isPlaying = false
      selected = index
    } label: {
      ExerciseIllustrationView(image: frames[index], cornerRadius: 10, inset: 3)
        .frame(width: 52, height: 52)
        .overlay {
          RoundedRectangle(cornerRadius: 10, style: .continuous)
            .strokeBorder(
              DesignTokens.color(isSelected ? .accent : .line, scheme: colorScheme),
              lineWidth: isSelected ? 2 : 1)
        }
    }
    .buttonStyle(.plain)
    .accessibilityLabel("Pose \(index + 1) of \(frames.count)")
    .accessibilityAddTraits(isSelected ? .isSelected : [])
  }
}

struct ExerciseDemonstration: View {
  let exercise: CatalogExercise

  var body: some View {
    let poses = ExerciseIllustration.poses(for: exercise)
    if !poses.isEmpty {
      ExerciseFramePlayer(frames: poses.map(\.image))
      if hasMuscles {
        ExerciseMuscleLegend(
          primaryMuscles: exercise.primaryMuscles, secondaryMuscles: exercise.secondaryMuscles
        )
        .syntaxCard()
      }
    } else if hasMuscles {
      MuscleMapView(
        primaryMuscles: exercise.primaryMuscles, secondaryMuscles: exercise.secondaryMuscles,
        compact: false)
    }
  }

  private var hasMuscles: Bool {
    !exercise.primaryMuscles.isEmpty || !exercise.secondaryMuscles.isEmpty
  }
}

struct ExerciseInstructions: View {
  let exercise: CatalogExercise

  @PaletteScheme private var colorScheme

  var body: some View {
    if exercise.baseExercise != nil || !exercise.localizedInstructions.isEmpty {
      VStack(alignment: .leading, spacing: DesignTokens.Spacing.sm) {
        if let reference = exercise.baseExercise {
          Text("Based on \(reference)")
            .font(DesignTokens.font(.label))
            .foregroundStyle(DesignTokens.color(.ink2, scheme: colorScheme))
        }
        if !exercise.localizedInstructions.isEmpty {
          DisclosureGroup {
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.sm) {
              ForEach(exercise.localizedInstructions.indices, id: \.self) { index in
                Text(exercise.localizedInstructions[index])
                  .font(DesignTokens.font(.body))
              }
            }
            .padding(.top, DesignTokens.Spacing.sm)
          } label: {
            Text("Form cues")
              .font(DesignTokens.font(.cardTitle))
          }
          .foregroundStyle(DesignTokens.color(.ink1, scheme: colorScheme))
          .disclosureGroupStyle(WorkoutReviewDisclosureStyle(id: "exercise-form-cues"))
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .syntaxCard()
    }
  }
}
