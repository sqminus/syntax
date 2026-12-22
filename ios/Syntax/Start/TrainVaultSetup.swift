import SwiftUI

struct TrainVaultSetup: View {
  let accessMessage: String?
  let chooseVault: () -> Void
  let createVaultOnDevice: () -> Void

  @PaletteScheme private var colorScheme

  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      if let accessMessage {
        failureText(accessMessage)
      }
      Button(TrainCopy.chooseVault, action: chooseVault)
        .buttonStyle(.syntaxPrimary(fullWidth: true))
      Button(TrainCopy.vaultOnDevice, action: createVaultOnDevice)
        .buttonStyle(.syntaxSecondary(fullWidth: true))
    }
  }

  private func failureText(_ message: String) -> some View {
    Text(message)
      .font(DesignTokens.font(.body))
      .foregroundStyle(DesignTokens.color(.red, scheme: colorScheme))
      .fixedSize(horizontal: false, vertical: true)
      .accessibilityAddTraits(.updatesFrequently)
  }
}
