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
  @State private var target = Language.ro
  @State private var aloud = true

  var body: some View {
    NavigationStack {
      List {
        Section {
          Text("Runs BAYAN's own speech model, translator and Romanian voice on this iPhone. Run the check first; after that you can talk. The first run downloads about 670 MB, so use Wi-Fi.")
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
        }
        Section {
          Picker("Translate into", selection: $target) {
            ForEach(Language.allCases) { Text($0.name).tag($0) }
          }
          Toggle("Say it aloud", isOn: $aloud)
          if check.recording {
            Button("Stop and translate") { check.stopTalking(into: target, aloud: aloud) }.bold()
          } else {
            Button("Start talking") { check.startTalking() }.disabled(check.busy || !check.canListen)
          }
        } header: {
          Text("Talk")
        } footer: {
          Text(check.recording ? "Listening. Speak for up to 20 seconds." : "Speak any of the three languages. Nothing you say leaves this iPhone.")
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
      .background(TranslatorHost(translator: check.translator).frame(width: 1, height: 1).accessibilityHidden(true))
    }
    .task { if CommandLine.arguments.contains("--self-test") { await check.selfTest() } }
    .onChange(of: check.busy) { _, busy in UIApplication.shared.isIdleTimerDisabled = busy }
  }
}
