import SwiftUI

enum TactileScrubField: Equatable {
  case weight(MassUnitSpec)
  case load(MassUnitSpec)
  case reps

  var increment: Double {
    switch self {
    case .weight(let unit), .load(let unit): FocusKeyboardStep.amount(unit)
    case .reps: 1
    }
  }
}

enum TactileScrubber {
  static let pointsPerStep: CGFloat = 12
  static let minimumDistance: CGFloat = 8
  static let repsLimit = 9_999

  static func isHorizontal(_ translation: CGSize) -> Bool {
    abs(translation.width) > abs(translation.height)
  }

  static func steps(for translation: CGFloat, pointsPerStep: CGFloat = pointsPerStep) -> Int {
    guard pointsPerStep > 0 else { return 0 }
    return Int((translation / pointsPerStep).rounded(.towardZero))
  }

  static func nudged(_ text: String, field: TactileScrubField, steps: Int) -> String {
    switch field {
    case .weight, .load:
      let current = Double(text.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
      let next = max(0, current + Double(steps) * field.increment)
      return SetEntryDraft.display(next)
    case .reps:
      let current = Int(text.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
      return String(min(repsLimit, max(0, current + steps)))
    }
  }

  static func applies(to kind: SetTableKind, field: FocusField, bodyweight: Bool) -> Bool {
    switch (kind, field) {
    case (.load, .weight): !bodyweight
    case (.load, .reps), (.bodyweight, .reps): true
    case (.loadedDistance, .load): true
    default: false
    }
  }
}

struct TactileScrubModifier: ViewModifier {
  var enabled: Bool
  var field: TactileScrubField
  @Binding var text: String
  @Environment(GymKeypadState.self) private var keypad: GymKeypadState?
  @State private var origin: String?
  @State private var appliedSteps = 0
  @State private var lockedDrag = false

  func body(content: Content) -> some View {
    if enabled {
      content
        .simultaneousGesture(scrubGesture)
        .onDisappear(perform: releaseLock)
    } else {
      content
    }
  }

  private var scrubGesture: some Gesture {
    DragGesture(minimumDistance: TactileScrubber.minimumDistance)
      .onChanged { value in
        guard TactileScrubber.isHorizontal(value.translation) else { return }
        if !lockedDrag {
          lockedDrag = true
          keypad?.lockHorizontalDrag()
        }
        if origin == nil {
          origin = text
          appliedSteps = 0
          ActiveWorkoutHaptics.prepare()
        }
        apply(steps: TactileScrubber.steps(for: value.translation.width))
      }
      .onEnded { _ in
        origin = nil
        appliedSteps = 0
        releaseLock()
      }
  }

  private func releaseLock() {
    guard lockedDrag else { return }
    lockedDrag = false
    DispatchQueue.main.async { keypad?.unlockHorizontalDrag() }
  }

  private func apply(steps: Int) {
    guard let origin, steps != appliedSteps else { return }
    text = TactileScrubber.nudged(origin, field: field, steps: steps)
    appliedSteps = steps
    ActiveWorkoutHaptics.scrubTick()
  }
}

extension View {
  func tactileScrub(
    enabled: Bool, field: TactileScrubField, text: Binding<String>
  ) -> some View {
    modifier(TactileScrubModifier(enabled: enabled, field: field, text: text))
  }
}
