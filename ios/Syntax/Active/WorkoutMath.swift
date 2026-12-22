import Foundation

enum WorkoutMath {
  static func targetSetCount(
    exerciseTarget: Int?, isCardio: Bool, isTimedOnly: Bool, userDefault: Int?
  ) -> Int {
    if let exerciseTarget { return exerciseTarget }
    if isCardio || isTimedOnly { return 1 }
    return userDefault ?? 4
  }

  static func focusAfterDrop(
    from source: Int, to destination: Int, focus: Int, count: Int
  ) -> Int? {
    guard count > 0 else { return nil }
    let last = count - 1
    let source = min(max(source, 0), last)
    let destination = min(max(destination, 0), last)
    let focus = min(max(focus, 0), last)
    guard source != destination else { return nil }
    if source == focus { return destination }
    if source < focus && destination >= focus { return focus - 1 }
    if source > focus && destination <= focus { return focus + 1 }
    return focus
  }

  static func overlaysAfterDeleting<Value>(_ overlays: [Int: Value], slot: Int) -> [Int: Value] {
    var shifted: [Int: Value] = [:]
    for (index, value) in overlays where index != slot {
      shifted[index > slot ? index - 1 : index] = value
    }
    return shifted
  }
}
