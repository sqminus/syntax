import SwiftUI

struct WatchActiveSetView: View {
  @ObservedObject var model: WatchSessionModel

  var body: some View {
    VStack(spacing: 6) {
      WatchSetDots(dots: model.setDots)
      exerciseHeader
      Spacer(minLength: 0)
      WatchHeroValues(model: model)
      Spacer(minLength: 0)
      logSetButton
    }
    .padding(.horizontal, 4)
    .padding(.top, 8)
    .focusable()
    .digitalCrownRotation(
      $model.crownValue, from: 0, through: crownMax, by: crownStep, sensitivity: .medium
    )
    .onChange(of: model.crownValue) { _, value in
      model.crownChanged(value)
    }
  }

  private var exerciseHeader: some View {
    HStack(spacing: 4) {
      chevron("‹", enabled: model.canSelectPrevious, action: model.selectPreviousExercise)
      Text(model.current?.name ?? "")
        .font(.caption.weight(.medium))
        .foregroundStyle(WatchInk.mute)
        .lineLimit(1)
        .truncationMode(.tail)
        .frame(maxWidth: .infinity)
      chevron("›", enabled: model.canSelectNext, action: model.selectNextExercise)
    }
  }

  private func chevron(_ glyph: String, enabled: Bool, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      Text(glyph)
        .font(.caption.weight(.semibold))
        .foregroundStyle(enabled ? WatchInk.ink : WatchInk.dim)
        .frame(width: 16, height: 18)
    }
    .buttonStyle(.plain)
    .disabled(!enabled)
  }

  private var logSetButton: some View {
    Button {
      model.logSet()
    } label: {
      Image(systemName: "checkmark")
        .font(.body.weight(.bold))
        .foregroundStyle(WatchInk.canvas)
        .frame(width: WatchDashboard.logSetWidth, height: WatchDashboard.logSetHeight)
        .background(WatchInk.ink, in: Capsule())
    }
    .buttonStyle(.plain)
    .frame(maxWidth: .infinity)
    .padding(.bottom, 2)
    .accessibilityLabel("Log set")
  }

  private var crownMax: Double {
    switch model.focus {
    case .reps: 100
    case .duration: 240
    case .distance: 200
    case .weight: 500
    }
  }

  private var crownStep: Double {
    switch model.focus {
    case .reps, .duration: 1
    case .distance: 0.1
    case .weight: 0.5
    }
  }
}

struct WatchSetDots: View {
  let dots: [WatchSetDot]

  var body: some View {
    HStack(spacing: 5) {
      ForEach(Array(dots.enumerated()), id: \.offset) { _, dot in
        dotView(dot)
      }
    }
    .frame(maxWidth: .infinity)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("Sets")
    .accessibilityValue(progressValue)
  }

  private var progressValue: String {
    let completed = dots.filter { $0 == .completed }.count
    return "\(completed + 1)"
  }

  @ViewBuilder
  private func dotView(_ dot: WatchSetDot) -> some View {
    switch dot {
    case .completed:
      Circle().fill(WatchInk.ink).frame(width: 6, height: 6)
    case .current:
      Circle()
        .stroke(WatchInk.ink, lineWidth: 1.5)
        .frame(width: 8, height: 8)
    case .remaining:
      Circle().fill(WatchInk.dim).frame(width: 6, height: 6)
    }
  }
}

struct WatchHeroValues: View {
  @ObservedObject var model: WatchSessionModel

  var body: some View {
    switch model.heroLayout {
    case .load(let weight, let reps):
      HStack(alignment: .firstTextBaseline, spacing: 6) {
        field(weight)
        separator("×")
        field(reps)
      }
    case .bodyweight(let reps):
      HStack(alignment: .firstTextBaseline, spacing: 6) {
        Text(WatchDashboard.bodyweightGlyph)
          .font(heroFont)
          .foregroundStyle(WatchInk.mute)
        separator("×")
        field(reps)
      }
    case .timed(let duration):
      field(duration)
    case .distance(let distance, let duration, let weight):
      VStack(spacing: 4) {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
          field(distance)
          if let duration {
            separator("·")
            field(duration)
          }
        }
        if let weight { field(weight) }
      }
    }
  }

  private func field(_ item: WatchHeroField) -> some View {
    let look = WatchDashboard.heroLook(text: item.text, focused: model.focus == item.focus)
    return Button {
      model.focus = item.focus
    } label: {
      Text(item.text)
        .font(heroFont)
        .foregroundStyle(heroColor(look.ink))
        .padding(.horizontal, look.focused ? 10 : 4)
        .padding(.vertical, look.focused ? 3 : 2)
        .background(look.focused ? WatchInk.ink : Color.clear, in: Capsule())
    }
    .buttonStyle(.plain)
  }

  private func heroColor(_ ink: WatchHeroInk) -> Color {
    switch ink {
    case .primary: WatchInk.ink
    case .placeholder: WatchInk.mute
    case .focused: WatchInk.canvas
    }
  }

  private func separator(_ glyph: String) -> some View {
    Text(glyph)
      .font(.title3.weight(.medium))
      .foregroundStyle(WatchInk.mute)
  }

  private var heroFont: Font {
    .system(size: 34, weight: .semibold, design: .rounded).monospacedDigit()
  }
}
