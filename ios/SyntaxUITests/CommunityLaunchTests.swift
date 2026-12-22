import XCTest

final class CommunityLaunchTests: XCTestCase {
  @MainActor
  func testLaunch() {
    let app = XCUIApplication()
    app.launch()
    XCTAssertTrue(app.wait(for: .runningForeground, timeout: 15))
  }
}
