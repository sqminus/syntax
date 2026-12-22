import SwiftUI
import UIKit

struct BottomTabBar: ViewModifier {
  @ViewBuilder
  func body(content: Content) -> some View {
    if #available(iOS 18, *) {
      content.tabViewStyle(.tabBarOnly)
    } else {
      content
    }
  }
}

struct BottomTabBarEnforcer: UIViewControllerRepresentable {
  func makeUIViewController(context: Context) -> Enforcer {
    Enforcer()
  }

  func updateUIViewController(_ controller: Enforcer, context: Context) {
    controller.apply()
  }

  final class Enforcer: UIViewController {
    override func didMove(toParent parent: UIViewController?) {
      super.didMove(toParent: parent)
      apply()
    }

    override func viewDidAppear(_ animated: Bool) {
      super.viewDidAppear(animated)
      apply()
    }

    func apply() {
      guard UIDevice.current.userInterfaceIdiom == .pad else { return }
      guard let tabBarController = owningTabBarController() else { return }
      if #available(iOS 18, *) {
        tabBarController.mode = .tabBar
        tabBarController.traitOverrides.horizontalSizeClass = .compact
      }
    }

    private func owningTabBarController() -> UITabBarController? {
      var controller: UIViewController? = self
      while let current = controller {
        if let tabBarController = current as? UITabBarController {
          return tabBarController
        }
        if let tabBarController = current.tabBarController {
          return tabBarController
        }
        controller = current.parent ?? current.presentingViewController
      }
      return view.window?.rootViewController as? UITabBarController
        ?? view.window?.rootViewController?.tabBarController
    }
  }
}
