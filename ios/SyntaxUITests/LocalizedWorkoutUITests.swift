import XCTest

#if DEBUG && targetEnvironment(simulator)

  /// Relaunch with the same isolated app-private directories. No system settings
  /// or simulator keyboard language changes are needed.
  final class LocalizedWorkoutUITests: XCTestCase {
    @MainActor
    private func launch(_ run: UUID, language: String, locale: String) -> XCUIApplication {
      let app = XCUIApplication()
      app.launchEnvironment["SYNTAX_SIMULATOR_RUN"] = run.uuidString
      app.launchArguments = [
        "-AppleLanguages", language == "en" ? "(en)" : "(\"\(language)\", en)",
        "-AppleLocale", locale, "-SYNTAX_TAB", "train", "-settings.units", "kg",
      ]
      app.launch()
      return app
    }

    @MainActor
    private func element(_ id: String, in app: XCUIApplication) -> XCUIElement {
      let item = app.descendants(matching: .any).matching(identifier: id).firstMatch
      XCTAssertTrue(item.waitForExistence(timeout: 15), "Missing \(id)")
      return item
    }

    @MainActor
    private func expectDraft(in app: XCUIApplication, name: String) {
      // The toolbar wrapper can report enabled even when the SwiftUI button is disabled.
      // Tap its center and check the draft itself, including after each relaunch.
      let finish = element("active-finish", in: app)
      finish.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
      XCTAssertFalse(
        app.descendants(matching: .any)["active-finish-confirm"].waitForExistence(timeout: 1))
      XCTAssertEqual(element("active-current-exercise", in: app).label, name)
      XCTAssertEqual(element("active-weight", in: app).value as? String, "62.5")
      XCTAssertEqual(element("active-reps", in: app).value as? String, "8")
      XCTAssertFalse(app.descendants(matching: .any)["focus-logged-set"].exists)
    }

    @MainActor
    func testUnloggedDraftSurvivesChineseEnglishRelaunch() {
      continueAfterFailure = false
      let run = UUID()
      let chinese = launch(run, language: "zh-Hans", locale: "zh_CN")
      let start = element("train-start-workout", in: chinese)
      XCTAssertEqual(start.label, "开始训练")
      start.tap()
      element("add-exercise", in: chinese).tap()
      let search = element("add-exercise-search", in: chinese)
      search.tap()
      // ASCII input exercises mixed-language search without requiring a Chinese IME.
      search.typeText("bench press")
      let bench = element("Bench Press", in: chinese)
      XCTAssertEqual(bench.label, "卧推")
      bench.tap()
      element("add-exercise-confirm", in: chinese).tap()
      element("active-weight", in: chinese).tap()
      for key in ["6", "2", "dot", "5"] {
        element("keypad-" + key, in: chinese).tap()
      }
      element("keyboard-next", in: chinese).tap()
      element("keypad-8", in: chinese).tap()
      element("keyboard-done", in: chinese).tap()
      expectDraft(in: chinese, name: "卧推")
      chinese.terminate()

      let english = launch(run, language: "en", locale: "en_US")
      XCTAssertEqual(element("train-start-workout", in: english).label, "Start workout")
      element("active-minibar", in: english).tap()
      expectDraft(in: english, name: "Bench Press")
      english.terminate()

      let resumed = launch(run, language: "zh-Hans", locale: "zh_SG")
      element("active-minibar", in: resumed).tap()
      expectDraft(in: resumed, name: "卧推")
    }

    @MainActor
    func testTraditionalChineseFallsBackToEnglish() {
      continueAfterFailure = false
      let app = launch(UUID(), language: "zh-Hant-TW", locale: "zh_TW")
      let start = element("train-start-workout", in: app)
      XCTAssertEqual(start.label, "Start workout")
      start.tap()
      element("add-exercise", in: app).tap()
      let search = element("add-exercise-search", in: app)
      search.tap()
      search.typeText("bench press")
      XCTAssertEqual(element("Bench Press", in: app).label, "Bench Press")
    }
  }
#endif
