import Foundation

/// Exercises the SDK without opening a vault.
struct DiagnosticsRunner: Sendable {
  func run() async -> String {
    do {
      let sample = "# 2026-01-01 Workout\n\n## Bench Press\n- 80kg × 5\n"
      let document = try parseDocument(markdown: sample)
      guard document.editability == .editable,
        document.exercises.first?.sets.count == 1
      else { return "Workout SDK check failed." }
      return "Workout SDK parsed one exercise and one set."
    } catch {
      SyntaxLog.failure(SyntaxLog.session, "Workout SDK check", error)
      return "Workout SDK check failed."
    }
  }
}
