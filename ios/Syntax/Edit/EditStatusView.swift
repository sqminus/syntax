import SwiftUI

/// Save status for one edit. "Saved." is shown only after a verified re-read.
struct EditStatusView: View {
  let acknowledgement: EditAcknowledgement
  let reload: () -> Void
  let retry: () -> Void
  let discard: () -> Void
  var showsDismiss = true

  @PaletteScheme private var colorScheme
  @State private var review: ReviewedHold?

  private struct ReviewedHold: Identifiable {
    let id = UUID()
    let hold: EditHold
  }

  var body: some View {
    statusBody(acknowledgement.statusContent)
      .frame(maxWidth: .infinity, alignment: .leading)
      .sheet(item: $review) { shown in
        EditReviewSheet(hold: shown.hold) {
          review = nil
          discard()
        }
      }
  }

  private func statusBody(_ content: EditStatusContent) -> some View {
    VStack(alignment: .leading, spacing: 12) {
      Text(content.message)
        .font(DesignTokens.font(.body))
        .foregroundStyle(DesignTokens.color(tone, scheme: colorScheme))
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityIdentifier("edit-status")
        .accessibilityValue(content.showsSaved ? "saved" : "not-saved")
        .accessibilityAddTraits(.updatesFrequently)
      if content.reloadTitle != nil || content.reviewTitle != nil || content.retryTitle != nil
        || dismissTitle(content) != nil
      {
        buttonRow(content)
      }
    }
  }

  private func buttonRow(_ content: EditStatusContent) -> some View {
    ViewThatFits(in: .horizontal) {
      HStack(spacing: 12) { buttons(content) }
      VStack(alignment: .leading, spacing: 12) { buttons(content) }
    }
    .buttonStyle(.syntaxSecondary)
  }

  @ViewBuilder
  private func buttons(_ content: EditStatusContent) -> some View {
    if let title = content.reloadTitle {
      Button(title, action: reload)
        .accessibilityIdentifier("edit-reload")
    }
    if let title = content.reviewTitle {
      Button(title) {
        review = heldEdit.map { ReviewedHold(hold: $0) }
      }
      .accessibilityIdentifier("edit-review")
    }
    if let title = content.retryTitle {
      Button(title, action: retry)
        .accessibilityIdentifier("edit-retry")
    }
    if let title = dismissTitle(content) {
      Button(title, action: discard)
        .accessibilityIdentifier("edit-dismiss")
    }
  }

  private func dismissTitle(_ content: EditStatusContent) -> String? {
    showsDismiss ? content.dismissTitle : nil
  }

  private var heldEdit: EditHold? {
    switch acknowledgement {
    case .conflict(let hold), .needsReview(let hold): hold
    case .idle, .pending, .saved, .failed: nil
    }
  }

  private var tone: DesignTokens.ColorName {
    switch acknowledgement {
    case .saved:
      return .green
    case .failed, .conflict, .needsReview:
      return .red
    case .idle, .pending:
      return .ink1
    }
  }
}

private struct EditReviewSheet: View {
  let hold: EditHold
  let discard: () -> Void

  @PaletteScheme private var colorScheme

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: 16) {
          Text(hold.message)
            .font(DesignTokens.font(.body))
            .foregroundStyle(DesignTokens.color(.ink1, scheme: colorScheme))
            .fixedSize(horizontal: false, vertical: true)
          candidateBlock
          Text(EditCopy.currentFile)
            .font(DesignTokens.font(.label))
            .foregroundStyle(DesignTokens.color(.ink2, scheme: colorScheme))
          Text(hold.currentText)
            .font(DesignTokens.font(.body))
            .foregroundStyle(DesignTokens.color(.ink1, scheme: colorScheme))
            .frame(maxWidth: .infinity, alignment: .leading)
          Text(hold.currentDigest)
            .font(DesignTokens.font(.label))
            .foregroundStyle(DesignTokens.color(.ink2, scheme: colorScheme))
            .textSelection(.enabled)
          Button(EditCopy.doneReviewing, action: discard)
            .buttonStyle(.syntaxSecondary)
            .accessibilityIdentifier("edit-finish-review")
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
      }
      .background {
        DesignTokens.color(.surface0, scheme: colorScheme).ignoresSafeArea()
      }
      .navigationTitle(EditCopy.reviewTitle)
      .navigationBarTitleDisplayMode(.inline)
      .accessibilityIdentifier("edit-review-sheet")
    }
  }

  @ViewBuilder
  private var candidateBlock: some View {
    if hold.candidateText.isEmpty {
      Text(EditCopy.editNotWritten)
        .font(DesignTokens.font(.body))
        .foregroundStyle(DesignTokens.color(.ink1, scheme: colorScheme))
    } else {
      Text(EditCopy.pendingEdit)
        .font(DesignTokens.font(.label))
        .foregroundStyle(DesignTokens.color(.ink2, scheme: colorScheme))
      Text(hold.candidateText)
        .font(DesignTokens.font(.body))
        .foregroundStyle(DesignTokens.color(.ink1, scheme: colorScheme))
        .frame(maxWidth: .infinity, alignment: .leading)
    }
  }
}

@MainActor
final class WorkoutEditStore: ObservableObject {
  @Published private(set) var acknowledgement: EditAcknowledgement = .idle
  @Published private(set) var latestRevision: EditableRevision?

  private let coordinator: SetCommitCoordinator

  init(coordinator: SetCommitCoordinator) {
    self.coordinator = coordinator
  }

  func commit(_ command: EditCommand) async {
    acknowledgement = .pending(
      EditNotice(commandID: command.id, message: EditCopy.saving, digest: nil)
    )
    do {
      acknowledgement = try await coordinator.commit(command)
    } catch {
      acknowledgement = .failed(
        EditNotice(commandID: command.id, message: EditCopy.notSaved, digest: nil)
      )
    }
  }

  func recover() async {
    let result = await coordinator.recover()
    if case .idle = result, case .saved = acknowledgement {
      return
    }
    acknowledgement = result
  }

  func reload() async {
    let path = acknowledgement.relativePath
    acknowledgement = await coordinator.discard(acknowledgement)
    guard let path else {
      return
    }
    if case .success(let revision) = await coordinator.readRevision(relativePath: path) {
      latestRevision = revision
    }
  }

  func retry() async {
    await recover()
  }

  func finishReview() async {
    acknowledgement = await coordinator.discard(acknowledgement)
  }
}
