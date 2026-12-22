import XCTest

@testable import Syntax

final class CatalogLocalizationTests: XCTestCase {
  private func resource(_ name: String) throws -> Data {
    let url = try XCTUnwrap(Bundle.main.url(forResource: name, withExtension: "json"))
    return try Data(contentsOf: url)
  }

  private func catalog() throws -> [CatalogExercise] {
    let data = try resource("exercise-catalog")
    let labels = try XCTUnwrap(
      CatalogLocalization.load(bundle: .main, language: "zh-Hans", catalog: data))
    return labels.localizeBuiltins(try ExerciseCatalog.load(from: data))
  }

  func testSelectionKeepsCanonicalNameAndWriteAliases() throws {
    let rows = try catalog()
    let names = ExerciseNameIndex(rows)
    for query in ["卧推", "平板卧推", "Ｂｅｎｃｈ　Ｐｒｅｓｓ", "Bench Press", "杠铃 bench", "bp"] {
      let results = CatalogSearch.results(in: rows, query: query, names: names)
      let row = try XCTUnwrap(results.first, query)
      XCTAssertEqual(row.catalogID, "bench-press", query)
      XCTAssertEqual(row.localizedName, "卧推")
      XCTAssertEqual(row.name, "Bench Press")
      XCTAssertEqual(
        ExerciseNameResolver.resolve(row.name, vaultNames: ["bench PRESS"], catalog: [row]),
        "bench PRESS")
    }
    XCTAssertNil(names.entry(named: "平板卧推"))
    let bench = try XCTUnwrap(names.entry(named: "Bench Press"))
    let decoded = try JSONDecoder().decode(CatalogExercise.self, from: JSONEncoder().encode(bench))
    XCTAssertNil(decoded.labels)
    XCTAssertEqual(decoded.name, "Bench Press")
    XCTAssertEqual(decoded.aliases, bench.aliases)
    XCTAssertEqual(decoded.localizedName, decoded.name)
  }

  func testLocalizedSearchRetainsAmbiguityWithoutChineseFuzzyMatches() throws {
    let rows = try catalog()
    let names = ExerciseNameIndex(rows)
    func results(_ query: String) -> [CatalogExercise] {
      CatalogSearch.results(in: rows, query: query, names: names)
    }
    XCTAssertEqual(results("平板卧推").map(\.id), ["bench-press"])
    XCTAssertEqual(results("哑铃二头弯举").map(\.id), ["dumbbell-curl"])
    let ambiguous = results("俯身划船")
    XCTAssertEqual(Set(ambiguous.map(\.id)), ["barbell-row", "dumbbell-row"])
    XCTAssertNil(TypedExercise.offer(for: "俯身划船", vaultNames: [], catalog: rows, listed: ambiguous))
    XCTAssertTrue(CatalogSearch.results(in: rows, query: "平板卧推", group: .legs).isEmpty)
    XCTAssertTrue(results("胸部").contains { $0.id == "bench-press" })
  }

  func testCustomExerciseCanReuseIDAndTranslatedName() throws {
    let rows = try catalog()
    let bench = try XCTUnwrap(rows.first { $0.id == "bench-press" })
    var custom = CatalogExercise(
      name: "卧推", type: .strength, primaryMuscles: ["chest"], secondaryMuscles: [],
      equipment: "barbell", muscleGroup: .chest, catalogID: bench.id, baseExercise: bench.name)
    let combined = CatalogSearch.merged([bench], with: [custom])
    XCTAssertEqual(
      CatalogSearch.results(in: combined, query: "卧推").map(\.name), ["卧推", "Bench Press"])
    custom.name = "周一卧推"
    XCTAssertEqual(custom.localizedName, "周一卧推")
    XCTAssertEqual(ExerciseCatalog.localizedTitle(for: custom.name), "周一卧推")
  }

  func testHistorySearchUsesAliasesOnlyForCanonicalHeadings() throws {
    let rows = try catalog()
    let index = ExerciseNameIndex(rows)
    let fields = ExerciseCatalog.historySearchNames(for: "Bench Press", using: index)
    XCTAssertTrue(fields.contains("卧推"))
    XCTAssertTrue(fields.contains("平板卧推"))
    XCTAssertTrue(fields.contains("Bench Press"))
    for userName in ["平板卧推", "周一卧推", "bench PRESS"] {
      XCTAssertEqual(ExerciseCatalog.historySearchNames(for: userName, using: index), [userName])
    }
    for name in ["Barbell Row", "Dumbbell Row"] {
      XCTAssertTrue(ExerciseCatalog.historySearchNames(for: name, using: index).contains("俯身划船"))
    }
    XCTAssertEqual(ExerciseNameResolver.resolve("平板卧推", vaultNames: [], catalog: rows), "平板卧推")
  }

  func testInstructionsLocaleAndIntegrityFallbacks() throws {
    let data = try resource("exercise-catalog")
    let pack = try resource("exercise-l10n-zh-Hans")
    let manifest = try resource("exercise-l10n-zh-Hans.manifest")
    let rows = try catalog()
    let plank = try XCTUnwrap(rows.first { $0.id == "plank" })
    XCTAssertEqual(plank.localizedInstructions.count, plank.instructions.count)
    XCTAssertNotEqual(plank.localizedInstructions, plank.instructions)
    let untranslated = try XCTUnwrap(
      rows.first { $0.labels?.name == nil && !$0.instructions.isEmpty })
    XCTAssertEqual(untranslated.localizedName, untranslated.name)
    XCTAssertEqual(untranslated.localizedInstructions, untranslated.instructions)
    for language in ["zh-Hant", "zh-TW", "en", "fr"] {
      XCTAssertNil(CatalogLocalization.load(bundle: .main, language: language, catalog: data))
    }
    XCTAssertNil(
      CatalogLocalization.validated(catalog: data, pack: pack + Data([32]), manifest: manifest))
    XCTAssertNil(
      CatalogLocalization.validated(catalog: data + Data([32]), pack: pack, manifest: manifest))
    XCTAssertNil(CatalogLocalization.validated(catalog: data, pack: pack, manifest: Data()))
  }
}
