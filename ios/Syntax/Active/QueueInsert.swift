import Foundation

/// New headings land at the end of the file; this is the order the session cards show.
enum QueueInsert {
  static func inserting(_ inserted: UInt32, after focus: UInt32, order: [UInt32]) -> [UInt32] {
    let kept = order.filter { $0 != inserted }
    guard let place = kept.firstIndex(of: focus) else {
      // The focused exercise is not in this order, so the new heading stays visible.
      return kept + [inserted]
    }
    var next = kept
    next.insert(inserted, at: place + 1)
    return next
  }

  static func inserting(_ inserted: [UInt32], after focus: UInt32, order: [UInt32]) -> [UInt32] {
    var next = order
    var anchor = focus
    for index in inserted {
      next = inserting(index, after: anchor, order: next)
      anchor = index
    }
    return next
  }

  /// Later headings take the index the parser assigns after the removed line.
  static func removing(_ removed: UInt32, from order: [UInt32]) -> [UInt32] {
    order.compactMap { item in
      if item == removed { return nil }
      return item > removed ? item - 1 : item
    }
  }

  static func focus(afterRemoving removed: UInt32, focus: UInt32, count: Int) -> UInt32 {
    guard count > 0 else { return 0 }
    let last = UInt32(count - 1)
    if focus > removed { return min(focus - 1, last) }
    return min(focus, last)
  }
}
