import SwiftUI

/// UIKit drops a presentation that starts while a menu, alert or dialog is still dismissing.
@MainActor
enum ModalHandoff {
  static let alertDismissal: Duration = .milliseconds(150)

  /// Runs `action` once an open `Menu` or context menu has closed.
  static func afterMenu(_ action: @escaping @MainActor () -> Void) {
    Task { @MainActor in
      await Task.yield()
      action()
    }
  }

  /// Runs `action` once an alert or confirmation dialog has finished dismissing.
  static func afterAlert(_ action: @escaping @MainActor () -> Void) {
    Task { @MainActor in
      await waitForAlertDismissal()
      action()
    }
  }

  static func waitForAlertDismissal() async {
    try? await Task.sleep(for: alertDismissal)
  }
}
