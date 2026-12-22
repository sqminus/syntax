import XCTest

@testable import Syntax

final class LocalizedSDKTests: XCTestCase {
  func testSearchLanguageDoesNotChangeFinishedMarkdown() throws {
    let url = try XCTUnwrap(Bundle.main.url(forResource: "exercise-catalog", withExtension: "json"))
    let data = try Data(contentsOf: url)
    let english = try ExerciseCatalog.load(from: data)
    let pack = try XCTUnwrap(
      CatalogLocalization.load(bundle: .main, language: "zh-Hans", catalog: data))
    let chinese = pack.localizeBuiltins(english)
    let expected = try finishedWorkout("Bench Press", catalog: english)
    for query in ["卧推", "平板卧推", "杠铃 bench", "bp"] {
      XCTAssertEqual(try finishedWorkout(query, catalog: chinese), expected, query)
    }
  }

  private func finishedWorkout(_ query: String, catalog: [CatalogExercise]) throws -> Data {
    let selected = try XCTUnwrap(CatalogSearch.results(in: catalog, query: query).first)
    XCTAssertEqual(selected.catalogID, "bench-press")
    let name = ExerciseNameResolver.resolve(selected.name, vaultNames: [], catalog: catalog)
    let start = try applyCommand(
      markdown: "", command: .startWorkout(title: "周一卧推", date: "2026-06-01"))
    let prepared = try editHeading(
      markdown: start.candidateMarkdown, edit: .appendExercises(names: [name, "自定义卧推"]))
    let set = SetSpec(
      weight: 62.5, unit: .kg, bodyweight: false, reps: 8, rpe: 8, warmup: false,
      note: "保留原文", duration: nil, distance: nil)
    let logged = try applyCommand(
      markdown: prepared.candidateMarkdown, command: .addSet(exerciseIndex: 0, draft: set))
    let done = try applyCommand(markdown: logged.candidateMarkdown, command: .finishWorkout)
    let view = try parseDocument(markdown: done.candidateMarkdown)
    XCTAssertEqual(view.exercises.first?.name, "Bench Press")
    XCTAssertEqual(view.exercises.first?.sets.first?.note, "保留原文")
    return Data(done.candidateMarkdown.utf8)
  }
}
