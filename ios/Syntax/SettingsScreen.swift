import SwiftUI

struct SettingsScreen: View {
  @Environment(\.workoutVault) private var workoutVault
  let vaultURL: URL?
  var inspectionState: VaultInspectionState = .idle
  var chooseVault: () -> Void = {}
  var done: (() -> Void)?

  @PaletteScheme private var colorScheme
  @Environment(\.openURL) private var openURL
  @Environment(\.scenePhase) private var scenePhase
  @AppStorage(AppSettingsKey.units) private var units = WeightUnit.kilograms
  @AppStorage(AppSettingsKey.theme) private var theme = AppTheme.system
  @AppStorage(AppSettingsKey.healthKit) private var healthKit = false
  @AppStorage(RestSettingsStore.defaultDurationKey) private var restSeconds = RestDuration.fallback
  @State private var healthProblem: HealthAuthorizationOutcome?

  var body: some View {
    List {
      trainingSection
      appearanceSection
      vaultSection
      integrationsSection
      if vaultURL != nil, let workoutVault { CalendarSettings(vault: workoutVault) }
      aboutSection
    }
    .listStyle(.insetGrouped)
    .scrollContentBackground(.hidden)
    .listRowSeparatorTint(DesignTokens.color(.line, scheme: colorScheme))
    .syntaxScreenBackground(colorScheme)
    .tint(DesignTokens.color(.accent, scheme: colorScheme))
    .navigationTitle("Settings")
    .navigationBarTitleDisplayMode(.large)
    .toolbar {
      if let done {
        ToolbarItem(placement: .topBarTrailing) {
          Button("Done", action: done)
            .font(DesignTokens.font(.label))
            .foregroundStyle(ink1)
            .tint(ink1)
            .accessibilityIdentifier("settings-done")
        }
      }
    }
  }

  private var trainingSection: some View {
    Section {
      SettingsSegmentedRow(title: String(localized: "Units")) {
        Picker("Units", selection: $units) {
          ForEach(WeightUnit.allCases) { unit in
            Text(unit.rawValue).tag(unit)
          }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .accessibilityIdentifier("settings-units")
      }
      .listRowBackground(rowBackground)
      Picker("Default rest", selection: $restSeconds) {
        ForEach(restChoices, id: \.self) { seconds in
          Text(RestChoice.label(seconds)).tag(seconds)
        }
      }
      .accessibilityIdentifier("settings-rest")
      .listRowBackground(rowBackground)
    } header: {
      SyntaxSectionLabel(String(localized: "Training"))
    }
    .font(DesignTokens.font(.body))
    .foregroundStyle(ink1)
  }

  private var appearanceSection: some View {
    Section {
      SettingsSegmentedRow(title: String(localized: "Theme")) {
        Picker("Theme", selection: $theme) {
          ForEach(AppTheme.allCases) { option in
            Text(option.label).tag(option)
          }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .accessibilityIdentifier("settings-theme")
      }
      .font(DesignTokens.font(.body))
      .foregroundStyle(ink1)
      .listRowBackground(rowBackground)
      Button {
        if let settings = URL(string: UIApplication.openSettingsURLString) {
          openURL(settings)
        }
      } label: {
        Label("Language", systemImage: "globe")
      }
      .accessibilityIdentifier("settings-language")
      .listRowBackground(rowBackground)
    } header: {
      SyntaxSectionLabel(String(localized: "Appearance"))
    }
  }

  private var vaultSection: some View {
    Section {
      VStack(alignment: .leading, spacing: 4) {
        Text(vaultURL?.lastPathComponent ?? "No vault selected")
          .font(DesignTokens.font(.body))
          .foregroundStyle(ink1)
          .accessibilityIdentifier("settings-vault-name")
        if let vaultURL {
          Text(SettingsVaultText.location(vaultURL))
            .font(DesignTokens.font(.caption))
            .foregroundStyle(DesignTokens.color(.ink2, scheme: colorScheme))
            .lineLimit(2)
            .truncationMode(.middle)
        }
      }
      .padding(.vertical, 2)
      .listRowBackground(rowBackground)
      Button(action: chooseVault) {
        HStack {
          Text(vaultURL == nil ? TrainCopy.chooseVault : TrainCopy.changeVault)
            .font(DesignTokens.font(.body))
            .foregroundStyle(DesignTokens.color(.accent, scheme: colorScheme))
          Spacer()
          Image(systemName: "chevron.right")
            .font(.footnote.weight(.semibold))
            .foregroundStyle(DesignTokens.color(.ink3, scheme: colorScheme))
            .accessibilityHidden(true)
        }
      }
      .accessibilityIdentifier("settings-change-vault")
      .listRowBackground(rowBackground)
      SettingsVaultExportRow(vaultURL: vaultURL)
        .listRowBackground(rowBackground)
      SettingsVaultAIRows(vaultURL: vaultURL, inspectionState: inspectionState)
    } header: {
      SyntaxSectionLabel(String(localized: "Vault & AI"))
    }
  }

  private var integrationsSection: some View {
    Section {
      GarminPairingRow()
        .listRowBackground(rowBackground)
      Toggle("Apple Health", isOn: $healthKit)
        .font(DesignTokens.font(.body))
        .foregroundStyle(ink1)
        .tint(DesignTokens.color(.green, scheme: colorScheme))
        .accessibilityIdentifier("settings-healthkit")
        .listRowBackground(rowBackground)
        .onChange(of: healthKit) { _, enabled in
          guard enabled else { return }
          healthProblem = nil
          Task { await authorizeHealth() }
        }
        .onAppear(perform: syncHealthToggle)
        .onChange(of: scenePhase) { _, phase in
          if phase == .active { syncHealthToggle() }
        }
    } header: {
      SyntaxSectionLabel(String(localized: "Integrations"))
    } footer: {
      integrationsFooter
    }
  }

  @ViewBuilder
  private var integrationsFooter: some View {
    if let message = SettingsHealthText.message(for: healthProblem) {
      VStack(alignment: .leading, spacing: 6) {
        Text(message)
          .foregroundStyle(ink1)
          .accessibilityIdentifier("settings-healthkit-status")
        if healthProblem == .denied {
          Button("Open Apple Health", action: openHealth)
            .foregroundStyle(DesignTokens.color(.accent, scheme: colorScheme))
            .accessibilityIdentifier("settings-healthkit-open")
        }
      }
      .font(DesignTokens.font(.caption))
    }
  }

  /// Anything other than authorized turns the toggle back off, so it never
  /// claims workouts are being copied, and the footer says why.
  private func authorizeHealth() async {
    let outcome = await HealthKitWorkoutWriter.shared.requestAuthorization()
    apply(outcome)
  }

  /// Permission can be revoked or granted in Apple Health while the app is backgrounded.
  private func syncHealthToggle() {
    guard healthKit || healthProblem == .denied else { return }
    guard let outcome = HealthKitWorkoutWriter.shared.currentAuthorization() else {
      healthKit = false
      return
    }
    if outcome == .authorized {
      healthProblem = nil
      return
    }
    if healthKit {
      apply(outcome)
    }
  }

  private func apply(_ outcome: HealthAuthorizationOutcome) {
    guard outcome != .authorized else {
      healthProblem = nil
      return
    }
    healthKit = false
    healthProblem = outcome
  }

  private func openHealth() {
    guard let health = URL(string: "x-apple-health://") else { return }
    openURL(health) { accepted in
      guard !accepted, let settings = URL(string: UIApplication.openSettingsURLString) else {
        return
      }
      openURL(settings)
    }
  }

  private var aboutSection: some View {
    Section {
      brandHeader
      illustrationCredit
      LegalLinksRow()
        .listRowBackground(rowBackground)
      NavigationLink {
        DiagnosticsScreen()
      } label: {
        Text("Diagnostics")
          .font(DesignTokens.font(.body))
      }
      .foregroundStyle(ink1)
      .listRowBackground(rowBackground)
    } header: {
      SyntaxSectionLabel(String(localized: "About"))
    }
  }

  private var brandHeader: some View {
    let markShape = RoundedRectangle(cornerRadius: 12, style: .continuous)
    return HStack(spacing: DesignTokens.Spacing.md) {
      Image("BrandMark")
        .resizable()
        .interpolation(.high)
        .frame(width: 56, height: 56)
        .clipShape(markShape)
        .overlay { markShape.strokeBorder(DesignTokens.color(.line, scheme: colorScheme)) }
        .accessibilityHidden(true)
      VStack(alignment: .leading, spacing: 2) {
        Text("Syntax")
          .font(DesignTokens.font(.cardTitle))
          .foregroundStyle(ink1)
        Text("Version \(AppVersion.display)")
          .font(DesignTokens.font(.caption).monospacedDigit())
          .foregroundStyle(DesignTokens.color(.ink3, scheme: colorScheme))
      }
    }
    .padding(.vertical, DesignTokens.Spacing.xs)
    .accessibilityElement(children: .combine)
    .accessibilityIdentifier("settings-version")
    .listRowBackground(rowBackground)
  }

  @ViewBuilder
  private var illustrationCredit: some View {
    if let url = ExerciseIllustration.licenseURL {
      Link(destination: url) {
        HStack {
          Text("Illustrations · Everkinetic (CC BY-SA 4.0)")
            .font(DesignTokens.font(.body))
          Spacer(minLength: DesignTokens.Spacing.sm)
          Image(systemName: "arrow.up.right")
            .font(.footnote.weight(.semibold))
            .accessibilityHidden(true)
        }
        .foregroundStyle(ink1)
        .contentShape(Rectangle())
      }
      .accessibilityLabel(ExerciseIllustration.attribution)
      .accessibilityIdentifier("settings-license")
      .listRowBackground(rowBackground)
    }
  }

  /// Keeps a rest saved before these choices existed selectable.
  private var restChoices: [Int] {
    RestChoice.seconds.contains(restSeconds)
      ? RestChoice.seconds : (RestChoice.seconds + [restSeconds]).sorted()
  }

  private var ink1: Color { DesignTokens.color(.ink1, scheme: colorScheme) }

  private var rowBackground: Color {
    DesignTokens.color(.surface1, scheme: colorScheme)
  }
}

/// Label beside a segmented picker, or above it once Dynamic Type leaves no room for both.
struct SettingsSegmentedRow<Control: View>: View {
  let title: String
  @ViewBuilder let control: () -> Control

  var body: some View {
    ViewThatFits(in: .horizontal) {
      HStack(spacing: DesignTokens.Spacing.md) {
        Text(title)
        Spacer(minLength: 0)
        control().fixedSize()
      }
      VStack(alignment: .leading, spacing: DesignTokens.Spacing.sm) {
        Text(title)
        control()
      }
    }
  }
}

enum SettingsVaultText {
  static func location(_ url: URL) -> String {
    if DefaultVaultFolder.isUbiquitous(url) {
      return "iCloud Drive"
    }
    if LocalVaultFolder.isInAppContainer(url) {
      return "On this device"
    }
    return url.deletingLastPathComponent().path
  }
}

enum SettingsHealthText {
  static func message(for problem: HealthAuthorizationOutcome?) -> String? {
    switch problem {
    case nil, .authorized: nil
    case .denied: "Permission is off. Enable Syntax in Apple Health → Sharing → Apps."
    case .unavailable: "Apple Health is not available on this device."
    case .failed(let message): "Apple Health error: \(message)"
    }
  }
}
