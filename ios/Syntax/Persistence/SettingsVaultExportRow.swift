import SwiftUI

/// Settings row that zips the open vault and hands it to the share sheet.
struct SettingsVaultExportRow: View {
  let vaultURL: URL?

  @PaletteScheme private var colorScheme
  @State private var archive: VaultArchive?
  @State private var exporting = false
  @State private var failed = false

  var body: some View {
    Button(action: export) {
      HStack {
        Text(VaultExportCopy.action)
          .font(DesignTokens.font(.body))
          .foregroundStyle(DesignTokens.color(.accent, scheme: colorScheme))
        Spacer()
        if exporting {
          ProgressView()
        } else {
          Image(systemName: "square.and.arrow.up")
            .font(.footnote.weight(.semibold))
            .foregroundStyle(DesignTokens.color(.ink3, scheme: colorScheme))
            .accessibilityHidden(true)
        }
      }
    }
    .disabled(vaultURL == nil || exporting)
    .accessibilityIdentifier("settings-export-vault")
    .sheet(item: $archive) { ActivityShareSheet(items: [$0.url]) }
    .alert(VaultExportCopy.failed, isPresented: $failed) {
      Button("OK", role: .cancel) {}
    }
  }

  private func export() {
    guard let vaultURL else { return }
    exporting = true
    Task {
      let zipped = await Task.detached(priority: .userInitiated) {
        try? VaultExporter.exportZip(of: vaultURL)
      }.value
      exporting = false
      if let zipped {
        archive = VaultArchive(url: zipped)
      } else {
        failed = true
      }
    }
  }
}

struct VaultArchive: Identifiable {
  let url: URL
  var id: URL { url }
}

enum VaultExportCopy {
  static let action = "Export Vault"
  static let failed = "The vault could not be exported."
}
