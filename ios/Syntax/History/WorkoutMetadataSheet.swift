import SwiftUI

struct WorkoutMetadataSheet: View {
  let model: SavedWorkoutEditor
  let originalDay: String?
  let originalDuration: String?
  @State private var date: Date
  @State private var duration: String
  @State private var dateEdited = false
  @State private var saving = false
  @State private var problem: String?
  @Environment(\.dismiss) private var dismiss
  @PaletteScheme private var colorScheme

  init(model: SavedWorkoutEditor, fileName: String) {
    self.model = model
    let day = HistoryDateText.resolve(
      heading: model.document?.heading?.date, metadata: model.document?.metadataValue("date"),
      title: model.document?.heading?.title, fileName: fileName)
    originalDay = model.document?.heading?.date
    originalDuration = model.document?.metadataValue("duration")
    _date = State(
      initialValue: day.flatMap { MuscleRecency.date(fromHeading: $0, calendar: Self.calendar) }
        ?? .now)
    _duration = State(initialValue: originalDuration ?? "")
  }

  var body: some View {
    NavigationStack {
      Form {
        DatePicker("Date", selection: $date, displayedComponents: .date)
          .onChange(of: date) { _, _ in dateEdited = true }
        Section {
          TextField("Duration", text: $duration, prompt: Text("45min"))
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .accessibilityIdentifier("workout-metadata-duration")
        } footer: {
          Text("Use 45min, 1h15min, or 30s.")
        }
        if let problem {
          Text(problem).foregroundStyle(DesignTokens.color(.red, scheme: colorScheme))
        }
      }
      .environment(\.calendar, Self.calendar)
      .environment(\.timeZone, Self.calendar.timeZone)
      .navigationTitle("Date and duration")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Cancel") { dismiss() }.disabled(saving)
        }
        ToolbarItem(placement: .confirmationAction) {
          Button("Save") { Task { await save() } }
            .disabled(
              saving || (durationChange.map { !WorkoutHeaderEdit.acceptsDuration($0) } ?? false))
        }
      }
    }
    .interactiveDismissDisabled(saving)
    .presentationDetents([.medium, .large])
  }

  private var durationChange: String? {
    let clean = duration.trimmingCharacters(in: .whitespacesAndNewlines)
    return clean == (originalDuration ?? "") ? nil : clean
  }

  private func save() async {
    saving = true
    defer { saving = false }
    let day = ActiveWorkoutFiles.isoDate(date, calendar: Self.calendar)
    let outcome = await model.updateWorkoutHeader(
      .details(day: dateEdited && day != originalDay ? day : nil, duration: durationChange))
    if outcome.isSaved {
      dismiss()
    } else {
      problem = outcome.statusContent.message
    }
  }

  private static let calendar = HistoryStatsDates.calendar
}
