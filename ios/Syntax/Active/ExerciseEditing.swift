import Foundation

/// The exercise card edits a document. Live controls are supplied by its enclosing screen.
@MainActor
protocol ExerciseEditing: ObservableObject {
  var document: DocumentView? { get }
  var readDigest: String? { get }
  var draft: SetEntryDraft { get }
  var setDefaults: SetDefaults { get }
  var pendingAddSet: UInt32? { get set }
  var organization: WorkoutOrganization { get }
  var queuedExercises: [ExerciseRecord] { get }
  var currentExercise: ExerciseRecord? { get }
  var blocksEntry: Bool { get }
  var retainsFocus: Bool { get }
  func drafts(for index: UInt32) -> [Int: SetEntryDraft]
  func bindFocusDrafts(_ focus: ExerciseFocusModel)
  func applyFocusCommand(_ command: WorkoutCommand) async -> Bool
  func selectExercise(_ index: UInt32)
  func showExercise(_ index: UInt32)
  func toggleCollapse(_ index: UInt32)
  func requestAddSet(for index: UInt32)
  func targetSetCount(for exercise: ExerciseRecord) -> Int
  func setLoggingMode(_ mode: ExerciseLoggingMode, for exerciseIndex: UInt32)
  func replaceExercise(_ exercise: ExerciseRecord, with name: String, vault: VaultStore?) async
  func removeExercise(_ exercise: ExerciseRecord, vault: VaultStore?) async
}

extension ActiveWorkoutModel: ExerciseEditing {
  var blocksEntry: Bool { setTimer.blocksEntry }
  var retainsFocus: Bool { false }
  func drafts(for index: UInt32) -> [Int: SetEntryDraft] { session?.drafts(for: index) ?? [:] }
}

extension ExerciseEditing {
  func supersetLabel(for exercise: UInt32) -> String? {
    for (index, group) in organization.supersets.enumerated() {
      if let member = group.exercises.firstIndex(of: exercise) {
        let letter = index < 26 ? String(UnicodeScalar(65 + index) ?? "A") : "\(index + 1)-"
        return "\(letter)\(member + 1)"
      }
    }
    return nil
  }
}

extension ExerciseEditing {
  func loggingMode(for exercise: ExerciseRecord) -> ExerciseLoggingMode {
    setDefaults.loggingModeOverride(for: exercise)
      ?? FocusExerciseKind.defaultLoggingMode(for: exercise)
  }
}
