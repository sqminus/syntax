import SwiftUI
import UIKit

struct DiagnosticsScreen: View {
  @PaletteScheme private var colorScheme
  @State private var report = ""
  @State private var isRunning = false

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      ScrollView {
        Text(bodyText)
          .font(.system(.footnote, design: .monospaced))
          .foregroundStyle(DesignTokens.color(report.isEmpty ? .ink2 : .ink1, scheme: colorScheme))
          .textSelection(.enabled)
          .frame(maxWidth: .infinity, alignment: .leading)
          .padding()
      }
      HStack(spacing: 12) {
        Button("Run diagnostics", action: run)
          .buttonStyle(.syntaxPrimary)
          .disabled(isRunning)
        Button("Copy") {
          UIPasteboard.general.string = report
        }
        .buttonStyle(.syntaxSecondary)
        .disabled(report.isEmpty)
        if !report.isEmpty {
          ShareLink(item: report) {
            Label("Share", systemImage: "square.and.arrow.up")
          }
          .buttonStyle(.syntaxSecondary)
        }
      }
      .padding(.horizontal)
      .padding(.bottom)
    }
    .syntaxScreenBackground(colorScheme)
    .navigationTitle("Diagnostics")
    .navigationBarTitleDisplayMode(.inline)
  }

  private var bodyText: String {
    if isRunning {
      return "Running diagnostics…"
    }
    if report.isEmpty {
      return "Checks that the workout SDK can read a sample workout. The check does not access your vault."
    }
    return report
  }

  private func run() {
    isRunning = true
    Task {
      let text = await DiagnosticsRunner().run()
      report = text
      isRunning = false
    }
  }
}
