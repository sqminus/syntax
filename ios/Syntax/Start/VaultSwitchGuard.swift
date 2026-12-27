import SwiftUI

/// Decides whether a live workout still belongs to the open vault.
enum VaultSwitchDecision {
  /// Compares folders, not bookmark URLs, so a re-resolved bookmark of the same folder matches.
  static func key(_ url: URL?) -> String? {
    url.map { $0.standardizedFileURL.resolvingSymlinksInPath().path }
  }

  /// The vault a session belongs to: the one open when its file first appeared.
  static func owner(sessionPath: String?, openVault: String?, previousOwner: String?) -> String? {
    guard sessionPath != nil else { return nil }
    return previousOwner ?? openVault
  }

  /// A closed vault (nil) is not a switch; the session may come back with it.
  static func shouldClear(sessionPath: String?, owner: String?, newVault: String?) -> Bool {
    guard sessionPath != nil, let owner, let newVault else { return false }
    return owner != newVault
  }
}

/// Drops a session that belongs to a vault that is no longer open. The workout
/// file stays in its vault; only the in-memory session and resume marker go, so
/// later sets cannot land in the new vault.
@MainActor
enum VaultSwitchCleanup {
  static let notice = "The open workout stays saved in the previous vault."

  static func clear(
    presentation: ActiveWorkoutPresentation, stale: ActiveWorkoutModel?,
    makeActive: (() -> ActiveWorkoutModel)?, restoreRoot: URL = SessionRestore.defaultRoot()
  ) {
    presentation.isPresented = false
    presentation.replacement = makeActive?()
    stale?.phase = .closing
    UpNextLink().clear()
    ScheduleLink().clear()
    stale?.resetAfterWorkout()
    try? SessionRestore(root: restoreRoot).clear()
  }
}

struct VaultSwitchGuard: ViewModifier {
  let vaultURL: URL?
  let session: ActiveWorkoutModel?
  let clearStale: () -> Void

  @PaletteScheme private var colorScheme
  @State private var owner: String?
  @State private var sessionPath: String?
  @State private var showsNotice = false

  func body(content: Content) -> some View {
    content
      .background {
        if let session {
          SessionPathProbe(model: session) { path in record(path) }
            .id(ObjectIdentifier(session))
        }
      }
      .onChange(of: VaultSwitchDecision.key(vaultURL)) { _, newVault in
        guard
          VaultSwitchDecision.shouldClear(
            sessionPath: sessionPath, owner: owner, newVault: newVault)
        else { return }
        owner = nil
        sessionPath = nil
        clearStale()
        showsNotice = true
      }
      .overlay(alignment: .top) {
        if showsNotice { notice.transition(.opacity) }
      }
      .task(id: showsNotice) {
        guard showsNotice else { return }
        try? await Task.sleep(for: .seconds(4))
        withAnimation { showsNotice = false }
      }
  }

  private var notice: some View {
    Text(VaultSwitchCleanup.notice)
      .font(DesignTokens.font(.label).weight(.regular))
      .foregroundStyle(DesignTokens.color(.ink1, scheme: colorScheme))
      .fixedSize(horizontal: false, vertical: true)
      .padding(.horizontal, DesignTokens.Spacing.md)
      .padding(.vertical, DesignTokens.Spacing.sm)
      .background(
        RoundedRectangle(cornerRadius: 12, style: .continuous)
          .fill(DesignTokens.color(.surface2, scheme: colorScheme))
      )
      .padding(.horizontal, DesignTokens.Spacing.lg)
      .padding(.top, DesignTokens.Spacing.sm)
      .onTapGesture { showsNotice = false }
      .accessibilityAddTraits(.updatesFrequently)
      .accessibilityIdentifier("train-vault-switch-notice")
  }

  private func record(_ path: String?) {
    sessionPath = path
    owner = VaultSwitchDecision.owner(
      sessionPath: path, openVault: VaultSwitchDecision.key(vaultURL), previousOwner: owner)
  }
}

// WHY: Watches one session's file path because the parent does not observe the ObservableObject model directly.
private struct SessionPathProbe: View {
  @ObservedObject var model: ActiveWorkoutModel
  let changed: (String?) -> Void

  var body: some View {
    Color.clear
      .accessibilityHidden(true)
      .onChange(of: model.hasWorkout, initial: true) { _, hasWorkout in
        changed(hasWorkout ? (model.relativePath ?? model.session?.workoutPath) : nil)
      }
  }
}
