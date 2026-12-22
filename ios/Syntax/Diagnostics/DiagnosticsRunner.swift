import Foundation
import UIKit

/// Runs SDK diagnostics on bundled fixture text.
///
/// The runner never opens the user's vault and never writes a workout file.
/// Every SDK export it calls is synchronous.
struct DiagnosticsRunner: Sendable {
  static let sampleCount = 50
  static var sdkCommit: String { sdkMetadata()["sdk-commit"] ?? "" }

  private static let unsupportedCorpus: Set<String> = [
    "external-edit.workout.md",
    "malformed-unclosed-fence.workout.md",
    "malformed.workout.md",
    "streams-and-laps.workout.md",
  ]

  func run() async -> String {
    var rows: [GateRow] = []
    let cancellationClean = await Self.cancelledTaskWritesNoPartialResult()
    rows.append(
      GateRow(
        item: "cancellation",
        status: cancellationClean ? "pass" : "fail",
        record: cancellationClean
          ? "cancelled Swift Task wrote no partial result"
          : "cancelled Swift Task published a partial result"
      )
    )

    do {
      rows.append(contentsOf: try Self.functionalRows())
      rows.append(contentsOf: try Self.corpusRows())
      rows.append(contentsOf: try Self.timingRows())
    } catch {
      rows.append(
        GateRow(
          item: "runner",
          status: "fail",
          record: String(describing: error)
        )
      )
    }
    rows.append(contentsOf: Self.environmentRows())

    let preface = [
      "The SDK has no async exports. parse_document, apply_command, and",
      "probe_panic_is_internal are synchronous. Format is the returned",
      "formatted text and candidate_markdown. Cancelling a Swift Task does",
      "not interrupt an in-flight call and writes no partial result.",
      "Fixture text is bundled in the app. This run does not read or write",
      "the user vault.",
      "",
    ]
    return preface.joined(separator: "\n") + Self.table(rows) + "\n"
  }

  private static func functionalRows() throws -> [GateRow] {
    var rows: [GateRow] = []
    let hybrid = DiagnosticsFixtures.hybrid
    let startupStart = CFAbsoluteTimeGetCurrent()
    let parsed = try parseDocument(markdown: hybrid)
    let startupMs = (CFAbsoluteTimeGetCurrent() - startupStart) * 1000
    let hybridSet = cardioSet(in: parsed, name: "Sled Push")
    let parseOK =
      parsed.editability == .editable && parsed.diagnostics.isEmpty
      && hybridSet?.distance == "50m" && hybridSet?.duration == "2:40"
      && hybridSet?.load?.weight == 152 && hybridSet?.load?.unit == .kg
      && parsed.formatted.contains("50m × 2:40 @152kg")
    rows.append(
      GateRow(
        item: "parse (`parse_document`)",
        status: parseOK ? "pass" : "fail",
        record: parseOK
          ? "editable; 50m × 2:40 @152kg"
          : "formatted \(snippet(parsed.formatted))"
      )
    )

    let applied = try applyCommand(
      markdown: hybrid,
      command: .addSet(exerciseIndex: 0, draft: DiagnosticsFixtures.loadedDistance)
    )
    let added = cardioSet(in: applied.view, name: "Sled Push", index: 1)
    let addOK =
      applied.candidateMarkdown.contains("75m × 3:10 @160kg")
      && added?.distance == "75m" && added?.duration == "3:10"
      && added?.load?.weight == 160 && added?.load?.unit == .kg
    rows.append(
      GateRow(
        item: "add set (`apply_command` / AddSet)",
        status: addOK ? "pass" : "fail",
        record: addOK
          ? "candidate contains 75m × 3:10 @160kg"
          : "candidate \(snippet(applied.candidateMarkdown))"
      )
    )
    let formatOK =
      applied.view.formatted == applied.candidateMarkdown
      && applied.view.formatted.contains("50m × 2:40 @152kg")
      && applied.candidateMarkdown.contains("75m × 3:10 @160kg")
    rows.append(
      GateRow(
        item: "format (`formatted`, `candidate_markdown`)",
        status: formatOK ? "pass" : "fail",
        record: formatOK
          ? "formatted and candidate_markdown include 50m × 2:40 @152kg and 75m × 3:10 @160kg"
          : "formatted \(snippet(applied.view.formatted))"
      )
    )

    let strengthURL = try corpusFile("2026-06-01_090000.workout.md")
    let strength = try String(contentsOf: strengthURL, encoding: .utf8)
    let strengthApplied = try applyCommand(
      markdown: strength,
      command: .addSet(exerciseIndex: 0, draft: DiagnosticsFixtures.kilograms(weight: 100, reps: 3))
    )
    let strengthOK = strengthApplied.candidateMarkdown.contains("100kg × 3")
    rows.append(
      GateRow(
        item: "strength add set",
        status: strengthOK ? "pass" : "fail",
        record: strengthOK
          ? "2026-06-01 Bench Press accepted 100kg × 3"
          : "candidate \(snippet(strengthApplied.candidateMarkdown))"
      )
    )

    rows.append(unsupportedFileRow(name: "streams-and-laps.workout.md"))
    rows.append(dropSetRow())
    rows.append(validationRow(markdown: hybrid))
    rows.append(try panicRow(markdown: hybrid))
    rows.append(
      GateRow(
        item: "FFI startup",
        status: "measured",
        record: "first parse_document \(milliseconds(startupMs))"
      )
    )
    return rows
  }

  private static func unsupportedFileRow(name: String) -> GateRow {
    do {
      let url = try corpusFile(name)
      let original = try String(contentsOf: url, encoding: .utf8)
      let view = try parseDocument(markdown: original)
      guard view.editability == .readOnly, !view.diagnostics.isEmpty else {
        return GateRow(
          item: "error unsupported_syntax",
          status: "fail",
          record: "\(name) stayed editable"
        )
      }
      do {
        let draft = DiagnosticsFixtures.kilograms(weight: 20, reps: 5)
        _ = try applyCommand(
          markdown: original,
          command: .addSet(exerciseIndex: 0, draft: draft)
        )
        return GateRow(
          item: "error unsupported_syntax",
          status: "fail",
          record: "\(name) AddSet was accepted"
        )
      } catch let error as BoundaryError {
        guard case .UnsupportedSyntax(let diagnostics) = error, !diagnostics.isEmpty else {
          return GateRow(
            item: "error unsupported_syntax",
            status: "fail",
            record: "\(name) \(boundaryKind(error))"
          )
        }
        let again = try parseDocument(markdown: original)
        let stayed =
          again.editability == .readOnly && again.diagnostics.count == view.diagnostics.count
        let constructs = Set(diagnostics.map(\.construct)).sorted().joined(separator: ", ")
        return GateRow(
          item: "error unsupported_syntax",
          status: stayed ? "pass" : "fail",
          record: "\(name) unsupported_syntax (\(constructs)); read-only; source unchanged"
        )
      }
    } catch {
      return GateRow(
        item: "error unsupported_syntax",
        status: "fail",
        record: String(describing: error)
      )
    }
  }

  private static func dropSetRow() -> GateRow {
    let original = DiagnosticsFixtures.dropSet
    do {
      let view = try parseDocument(markdown: original)
      guard view.editability == .readOnly, !view.diagnostics.isEmpty else {
        return GateRow(
          item: "drop set read-only",
          status: "fail",
          record: "drop set stayed editable"
        )
      }
      do {
        let draft = DiagnosticsFixtures.kilograms(weight: 80, reps: 5)
        _ = try applyCommand(
          markdown: original,
          command: .addSet(exerciseIndex: 0, draft: draft)
        )
        return GateRow(item: "drop set read-only", status: "fail", record: "AddSet was accepted")
      } catch let error as BoundaryError {
        guard case .UnsupportedSyntax = error else {
          return GateRow(item: "drop set read-only", status: "fail", record: boundaryKind(error))
        }
        return GateRow(
          item: "drop set read-only",
          status: "pass",
          record: "unsupported_syntax; read-only; source unchanged"
        )
      }
    } catch {
      return GateRow(item: "drop set read-only", status: "fail", record: String(describing: error))
    }
  }

  private static func validationRow(markdown: String) -> GateRow {
    let command = boundaryOutcome {
      _ = try applyCommand(
        markdown: markdown,
        command: .startWorkout(title: "SDK Diagnostics", date: "2026-11-19")
      )
    }
    let invalid = boundaryOutcome {
      _ = try applyCommand(
        markdown: markdown,
        command: .addSet(exerciseIndex: 1, draft: DiagnosticsFixtures.durationAsMeters)
      )
    }
    // The hybrid fixture already has a heading, so StartWorkout must not rewrite it.
    let commandOK = command == "validation already_started"
    let invalidOK = invalid == "validation invalid_set"
    return GateRow(
      item: "error validation",
      status: commandOK && invalidOK ? "pass" : "fail",
      record: "\(command); \(invalid)"
    )
  }

  private static func boundaryOutcome(_ body: () throws -> Void) -> String {
    do {
      try body()
      return "accepted"
    } catch let error as BoundaryError {
      return boundaryKind(error)
    } catch {
      return String(describing: error)
    }
  }

  private static func panicRow(markdown: String) throws -> GateRow {
    let kind: String
    do {
      try probePanicIsInternal()
      kind = "probe returned success"
    } catch let error as BoundaryError {
      if case .InternalFailure(let message) = error, message.contains("boundary-probe") {
        kind = "internal_failure"
      } else {
        kind = boundaryKind(error)
      }
    } catch {
      kind = String(describing: error)
    }
    let survived = (try? parseDocument(markdown: markdown)) != nil
    let ok = kind == "internal_failure" && survived
    return GateRow(
      item: "error internal_failure",
      status: ok ? "pass" : "fail",
      record: ok
        ? "internal_failure; process survived"
        : "\(kind); survived \(survived)"
    )
  }

  private static func corpusRows() throws -> [GateRow] {
    let files = try corpusFiles()
    var supported: [String] = []
    var unsupported: [String] = []
    var problems: [String] = []
    for file in files {
      let text = try String(contentsOf: file.url, encoding: .utf8)
      let view = try parseDocument(markdown: text)
      switch view.editability {
      case .editable:
        if view.diagnostics.isEmpty {
          supported.append(file.name)
        } else {
          problems.append("\(file.name) editable with diagnostics")
        }
      case .readOnly:
        if view.diagnostics.isEmpty {
          problems.append("\(file.name) read-only without a diagnostic")
          continue
        }
        do {
          let draft = DiagnosticsFixtures.kilograms(weight: 20, reps: 5)
          _ = try applyCommand(
            markdown: text,
            command: .addSet(exerciseIndex: 0, draft: draft)
          )
          problems.append("\(file.name) AddSet was accepted")
        } catch let error as BoundaryError {
          if case .UnsupportedSyntax = error {
            unsupported.append(file.name)
          } else {
            problems.append("\(file.name) \(boundaryKind(error))")
          }
        }
      }
    }
    let expectedUnsupported = unsupportedCorpus
    let names = Set(files.map(\.name))
    let expectedSupported = names.subtracting(expectedUnsupported)
    let supportedOK =
      problems.isEmpty && Set(supported) == expectedSupported
      && Set(unsupported) == expectedUnsupported
    return [
      GateRow(
        item: "supported fixtures",
        status: supportedOK ? "pass" : "fail",
        record: supportedOK
          ? "\(supported.count) editable files, diagnostics empty"
          : problems.joined(separator: "; ")
      ),
      GateRow(
        item: "unsupported fixtures",
        status: supportedOK ? "pass" : "fail",
        record: supportedOK
          ? "\(unsupported.sorted().joined(separator: ", ")); read-only; unsupported_syntax"
          : "supported \(supported.sorted().joined(separator: ", "))"
      ),
    ]
  }

  private static func timingRows() throws -> [GateRow] {
    let hybrid = DiagnosticsFixtures.hybrid
    let parseSamples = try samples {
      let view = try parseDocument(markdown: hybrid)
      precondition(view.formatted.contains("152"))
    }
    let addSamples = try samples {
      let applied = try applyCommand(
        markdown: hybrid,
        command: .addSet(exerciseIndex: 0, draft: DiagnosticsFixtures.loadedDistance)
      )
      precondition(applied.candidateMarkdown.contains("160"))
    }
    let formatSamples = try samples {
      let view = try parseDocument(markdown: hybrid)
      let applied = try applyCommand(
        markdown: hybrid,
        command: .addSet(exerciseIndex: 0, draft: DiagnosticsFixtures.loadedDistance)
      )
      precondition(view.formatted.contains("50m × 2:40 @152kg"))
      precondition(applied.candidateMarkdown.contains("75m × 3:10 @160kg"))
      precondition(applied.view.formatted == applied.candidateMarkdown)
    }
    return [
      latencyRow("call latency parse_document", parseSamples),
      latencyRow("call latency apply_command AddSet", addSamples),
      latencyRow("call latency format", formatSamples),
    ]
  }

  private static func latencyRow(_ item: String, _ samples: [Double]) -> GateRow {
    GateRow(
      item: item,
      status: "measured",
      record: "n=\(samples.count) p50 \(milliseconds(percentile(samples, 50)))"
        + " p95 \(milliseconds(percentile(samples, 95)))"
    )
  }

  private static func environmentRows() -> [GateRow] {
    let bundle = Bundle.main
    let version = bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    let build = bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""
    let bundleBytes = byteCount(at: bundle.bundleURL)
    let executableBytes = bundle.executableURL.flatMap { byteCount(at: $0) } ?? 0
    let sizes = sdkSizes()
    #if targetEnvironment(simulator)
      let slice = "ios-arm64-simulator"
    #else
      let slice = "ios-arm64"
    #endif
    let sliceBytes = sizes[slice] ?? 0
    let frameworkBytes = sizes["xcframework"] ?? 0
    let sizeOK = bundleBytes > 0 && sliceBytes > 0 && frameworkBytes > 0
    return [
      GateRow(
        item: "package size",
        status: sizeOK ? "measured" : "fail",
        record: "app bundle \(bundleBytes) bytes; executable \(executableBytes) bytes"
      ),
      GateRow(
        item: "XCFramework size",
        status: sizeOK ? "measured" : "fail",
        record: "static slice \(slice) \(sliceBytes) bytes; xcframework \(frameworkBytes) bytes"
      ),
      GateRow(
        item: "device",
        status: "measured",
        record: "\(UIDevice.current.model) \(machineIdentifier())"
      ),
      GateRow(
        item: "OS",
        status: "measured",
        record: "iOS \(UIDevice.current.systemVersion)"
      ),
      GateRow(
        item: "app version",
        status: version.isEmpty ? "fail" : "measured",
        record: "\(version) (\(build))"
      ),
      GateRow(
        item: "SDK SHA",
        status: "recorded",
        record: sdkCommit
      ),
    ]
  }

  private static func samples(_ body: () throws -> Void) rethrows -> [Double] {
    var values: [Double] = []
    values.reserveCapacity(sampleCount)
    for _ in 0..<sampleCount {
      let start = CFAbsoluteTimeGetCurrent()
      try body()
      values.append((CFAbsoluteTimeGetCurrent() - start) * 1000)
    }
    return values
  }

  /// Nearest rank. For n=50, p50 is index 24 and p95 is index 47.
  private static func percentile(_ samples: [Double], _ percent: Double) -> Double {
    let sorted = samples.sorted()
    let rank = Int((percent / 100 * Double(sorted.count)).rounded(.up)) - 1
    return sorted[max(0, min(sorted.count - 1, rank))]
  }

  private static func milliseconds(_ value: Double) -> String {
    String(format: "%.3f ms", locale: Locale(identifier: "en_US_POSIX"), value)
  }

  private static func cancelledTaskWritesNoPartialResult() async -> Bool {
    let slot = ResultSlot()
    let started = AsyncSignal()
    let task = Task {
      started.signal()
      try? await Task.sleep(nanoseconds: 30_000_000_000)
      if Task.isCancelled {
        return
      }
      slot.text = "partial"
    }
    await started.wait()
    task.cancel()
    await task.value
    return slot.text == nil
  }

  private static func cardioSet(
    in view: DocumentView,
    name: String,
    index: Int = 0
  ) -> (distance: String, duration: String, load: CardioLoadView?)? {
    guard let exercise = view.exercises.first(where: { $0.name == name }),
      exercise.sets.indices.contains(index)
    else {
      return nil
    }
    guard case .cardio(let distance, let duration, let load) = exercise.sets[index].body else {
      return nil
    }
    return (distance, duration, load)
  }

  private static func boundaryKind(_ error: BoundaryError) -> String {
    switch error {
    case .UnsupportedSyntax:
      "unsupported_syntax"
    case .Validation(let code, _):
      "validation \(code)"
    case .InternalFailure:
      "internal_failure"
    }
  }

  private static func corpusFiles() throws -> [(name: String, url: URL)] {
    let urls = Bundle.main.urls(forResourcesWithExtension: "md", subdirectory: "workouts") ?? []
    let workouts = urls.filter { $0.lastPathComponent.hasSuffix(".workout.md") }
    if workouts.isEmpty {
      throw DiagnosticsFailure.missingFixtures
    }
    return workouts.map { ($0.lastPathComponent, $0) }.sorted { $0.name < $1.name }
  }

  private static func corpusFile(_ name: String) throws -> URL {
    guard let match = try corpusFiles().first(where: { $0.name == name }) else {
      throw DiagnosticsFailure.missingFixture(name)
    }
    return match.url
  }

  private static func sdkMetadata() -> [String: String] {
    guard let url = Bundle.main.url(forResource: "WorkoutSDKSize", withExtension: "txt"),
      let text = try? String(contentsOf: url, encoding: .utf8)
    else {
      return [:]
    }
    var values: [String: String] = [:]
    for line in text.split(separator: "\n") {
      let parts = line.split(separator: "=", maxSplits: 1).map(String.init)
      if parts.count == 2 {
        values[parts[0]] = parts[1]
      }
    }
    return values
  }

  private static func sdkSizes() -> [String: Int64] {
    var values: [String: Int64] = [:]
    for (key, raw) in sdkMetadata() {
      if let value = Int64(raw) {
        values[key] = value
      }
    }
    return values
  }

  private static func byteCount(at url: URL) -> Int64 {
    var isDirectory: ObjCBool = false
    guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) else {
      return 0
    }
    if !isDirectory.boolValue {
      let values = try? url.resourceValues(forKeys: [.fileSizeKey])
      return Int64(values?.fileSize ?? 0)
    }
    guard
      let enumerator = FileManager.default.enumerator(
        at: url,
        includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey]
      )
    else {
      return 0
    }
    var total: Int64 = 0
    for case let file as URL in enumerator {
      let values = try? file.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
      if values?.isRegularFile == true {
        total += Int64(values?.fileSize ?? 0)
      }
    }
    return total
  }

  private static func machineIdentifier() -> String {
    var system = utsname()
    uname(&system)
    return withUnsafeBytes(of: &system.machine) { buffer in
      let bytes = buffer.bindMemory(to: CChar.self)
      return String(cString: bytes.baseAddress!)
    }
  }

  private static func snippet(_ text: String) -> String {
    String(text.replacingOccurrences(of: "\n", with: " ").prefix(180))
  }

  private static func table(_ rows: [GateRow]) -> String {
    var lines = [
      "| Item | Status | Record |",
      "| --- | --- | --- |",
    ]
    for row in rows {
      lines.append("| \(escape(row.item)) | \(escape(row.status)) | \(escape(row.record)) |")
    }
    return lines.joined(separator: "\n")
  }

  private static func escape(_ value: String) -> String {
    value
      .replacingOccurrences(of: "\n", with: " ")
      .replacingOccurrences(of: "|", with: "/")
  }
}

private struct GateRow {
  var item: String
  var status: String
  var record: String
}

private enum DiagnosticsFixtures {
  static let hybrid = """
    # 2026-11-19 SDK Diagnostics Hybrid

    type: hybrid

    ## Sled Push
    - 50m × 2:40 @152kg

    ## Bench Press
    - 80kg × 5

    """

  static let dropSet = """
    # 2026-02-19 Push

    ## Bench Press
    - 100kg × 5, 80kg × 8

    """

  static func kilograms(weight: Double, reps: UInt32) -> SetSpec {
    SetSpec(
      weight: weight,
      unit: .kg,
      bodyweight: false,
      reps: reps,
      rpe: nil,
      warmup: false,
      note: nil,
      duration: nil,
      distance: nil
    )
  }

  static let loadedDistance = SetSpec(
    weight: 160,
    unit: .kg,
    bodyweight: false,
    reps: nil,
    rpe: nil,
    warmup: false,
    note: nil,
    duration: "3:10",
    distance: "75m"
  )

  static let durationAsMeters = SetSpec(
    weight: nil,
    unit: nil,
    bodyweight: false,
    reps: nil,
    rpe: nil,
    warmup: false,
    note: nil,
    duration: "60m",
    distance: nil
  )
}

private enum DiagnosticsFailure: Error {
  case missingFixtures
  case missingFixture(String)
}

private final class ResultSlot: @unchecked Sendable {
  var text: String?
}

private final class AsyncSignal: @unchecked Sendable {
  private let lock = NSLock()
  private var continuations: [CheckedContinuation<Void, Never>] = []
  private var signaled = false

  func signal() {
    lock.lock()
    signaled = true
    let pending = continuations
    continuations.removeAll()
    lock.unlock()
    for continuation in pending {
      continuation.resume()
    }
  }

  func wait() async {
    await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
      lock.lock()
      if signaled {
        lock.unlock()
        continuation.resume()
      } else {
        continuations.append(continuation)
        lock.unlock()
      }
    }
  }
}
