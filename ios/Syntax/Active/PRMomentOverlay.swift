import SwiftUI

struct PRMomentOverlay: ViewModifier {
  var exercise: ExerciseRecord

  @Environment(ExerciseHistoryIndex.self) private var history: ExerciseHistoryIndex?
  @PaletteScheme private var colorScheme
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @AppStorage(AppSettingsKey.units) private var unit = WeightUnit.kilograms
  @State private var moment = PRMomentState()
  @State private var firstTap = 0
  @State private var secondTap = 0

  func body(content: Content) -> some View {
    content
      .environment(\.colorScheme, invertedScheme)
      .background { flashFill }
      .sensoryFeedback(.impact(weight: .heavy, intensity: 1), trigger: firstTap)
      .sensoryFeedback(.impact(weight: .heavy, intensity: 0.9), trigger: secondTap)
      .onChange(of: exercise, initial: true) { _, _ in
        consider()
      }
      .task(id: moment.generation) { await play(generation: moment.generation) }
      .onDisappear { moment.clear() }
  }

  private var invertedScheme: ColorScheme {
    guard moment.flashing, !reduceMotion else { return colorScheme }
    return colorScheme == .dark ? .light : .dark
  }

  @ViewBuilder
  private var flashFill: some View {
    if moment.flashing {
      RoundedRectangle(cornerRadius: DesignTokens.radius(.card), style: .continuous)
        .fill(flashColor)
        .padding(-DesignTokens.Spacing.md)
        .allowsHitTesting(false)
    }
  }

  private var flashColor: Color {
    if reduceMotion {
      return DesignTokens.color(.surface2, scheme: colorScheme).opacity(0.9)
    }
    return DesignTokens.color(.ink1, scheme: colorScheme)
  }

  private func consider() {
    let started = moment.sync(
      exercise: exercise.index, sets: exercise.sets,
      bests: history?.bests(for: exercise.name), unit: unit)
    guard started else { return }
    firstTap += 1
  }

  private func play(generation: Int) async {
    guard generation > 0, moment.generation == generation, moment.isActive else { return }
    try? await Task.sleep(for: .milliseconds(90))
    guard !Task.isCancelled, moment.generation == generation else { return }
    secondTap += 1
    try? await Task.sleep(for: .milliseconds(220))
    guard !Task.isCancelled, moment.generation == generation else { return }
    withAnimation(reduceMotion ? .easeOut(duration: 0.2) : .easeInOut(duration: 0.28)) {
      moment.endFlash(generation: generation)
    }
  }
}

extension View {
  func prMomentOverlay(exercise: ExerciseRecord) -> some View {
    modifier(PRMomentOverlay(exercise: exercise))
  }
}
