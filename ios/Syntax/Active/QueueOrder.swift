import Foundation

enum QueueOrder {
  struct Placement: Equatable {
    var order: [UInt32]
    var focus: UInt32
  }

  /// Logged exercises keep their index. The focus offset is computed only after
  /// that check, so a refused drop does not follow a move that will not happen.
  static func placement(
    order: [UInt32],
    logged: Set<UInt32>,
    from source: Int,
    to destination: Int,
    focus: Int
  ) -> Placement? {
    guard let bounds = clamped(count: order.count, source: source, destination: destination)
    else { return nil }
    let next = rearranged(order, from: bounds.source, to: bounds.destination)
    guard stayed(order, next, logged: logged) else { return nil }
    guard
      let focusIndex = WorkoutMath.focusAfterDrop(
        from: bounds.source,
        to: bounds.destination,
        focus: focus,
        count: order.count
      )
    else { return nil }
    return Placement(order: next, focus: next[focusIndex])
  }

  private static func clamped(
    count: Int, source: Int, destination: Int
  ) -> (source: Int, destination: Int)? {
    guard count > 0 else { return nil }
    let last = count - 1
    let source = min(max(source, 0), last)
    let destination = min(max(destination, 0), last)
    guard source != destination else { return nil }
    return (source, destination)
  }

  private static func rearranged(
    _ order: [UInt32], from source: Int, to destination: Int
  ) -> [UInt32] {
    var next = order
    let item = next.remove(at: source)
    next.insert(item, at: destination)
    return next
  }

  private static func stayed(
    _ before: [UInt32], _ after: [UInt32], logged: Set<UInt32>
  ) -> Bool {
    for (index, identifier) in before.enumerated() where logged.contains(identifier) {
      if after[index] != identifier { return false }
    }
    return true
  }
}
