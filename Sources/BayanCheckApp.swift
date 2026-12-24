import SwiftUI
import UIKit

@main
struct BayanCheckApp: App {
  var body: some Scene {
    WindowGroup { CheckView() }
  }
}

struct CheckView: View {
  @StateObject private var check = Check()

  var body: some View {
    NavigationStack {
      List {
        Section {
          Text("Runs BAYAN's own speech model and Romanian voice on this iPhone, and shows how much memory and time they take. The first run downloads about 670 MB, so use Wi-Fi.")
            .font(.subheadline)
        }
        if let progress = check.progress {
          Section {
            VStack(alignment: .leading, spacing: 8) {
              Text(progress.label).font(.subheadline)
              if let part = progress.part { ProgressView(value: part) } else { ProgressView() }
            }
          }
        }
        Section {
          Button("Run the check") { check.run() }.disabled(check.busy)
          Button("Record 6 seconds and read it back") { check.listen() }
            .disabled(check.busy || !check.canListen)
        }
        if !check.lines.isEmpty {
          Section("Results") {
            ForEach(Array(check.lines.enumerated()), id: \.offset) { _, line in
              Text(line).font(.footnote.monospaced()).textSelection(.enabled)
            }
          }
          Section {
            ShareLink("Share the results", item: check.lines.joined(separator: "\n"))
          }
        }
      }
      .navigationTitle("BAYAN Check")
    }
    .onChange(of: check.busy) { _, busy in UIApplication.shared.isIdleTimerDisabled = busy }
  }
}
