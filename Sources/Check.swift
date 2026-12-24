import Foundation
import UIKit

@MainActor
final class Check: ObservableObject {
  struct Progress {
    let label: String
    let part: Double?
  }

  @Published private(set) var lines: [String] = []
  @Published private(set) var progress: Progress?
  @Published private(set) var busy = false
  @Published private(set) var canListen = false
  private var engine: Engine?
  private static let stepKey = "step"

  init() {
    // iOS closes an app that needs too much memory without a word, so each step is noted before it starts.
    if let step = UserDefaults.standard.string(forKey: Self.stepKey) {
      lines = ["The last check was cut off while: \(step).", "If the app closed by itself, this iPhone probably ran out of memory."]
    }
  }

  private func step(_ label: String) {
    UserDefaults.standard.set(label, forKey: Self.stepKey)
    progress = Progress(label: label, part: nil)
  }

  private func begin() {
    busy = true
  }

  private func finish(_ error: Error?) {
    if let error { lines.append("Stopped: \(error.localizedDescription)") }
    UserDefaults.standard.removeObject(forKey: Self.stepKey)
    progress = nil
    busy = false
  }

  func run() {
    begin()
    canListen = false
    engine = nil
    lines = [
      "\(Device.model), iOS \(UIDevice.current.systemVersion), \(Device.megabytes(ProcessInfo.processInfo.physicalMemory)) MB of memory",
      "Before: \(Device.memoryLine())",
    ]
    Task {
      do {
        try await measure()
        finish(nil)
      } catch {
        finish(error)
      }
    }
  }

  private func measure() async throws {
    step("asking what Apple's engines offer")
    lines += await Device.appleEngines()

    step("downloading the speech model")
    let folder = try await Models.fetch { label, part in
      Task { @MainActor in if self.busy { self.progress = Progress(label: label, part: part) } }
    }

    step("loading the speech model")
    let (engine, loading) = await timed { Engine(folder: folder) }
    self.engine = engine
    lines.append("Speech model loaded in \(loading) ms: \(Device.memoryLine())")

    for name in ["talk-ro", "talk-ru"] {
      step("reading \(name)")
      guard let url = Bundle.main.url(forResource: "audio/\(name)", withExtension: "wav") else {
        throw CheckError(message: "\(name) is missing from the app")
      }
      let sound = try Sound.read(url)
      var spent = 0
      var texts: [String] = []
      // Five seconds at a time, about the length of one clause.
      for start in stride(from: 0, to: sound.count, by: 80_000) {
        let part = Array(sound[start..<min(start + 80_000, sound.count)])
        let (text, took) = await timed { engine.read(part) }
        spent += took
        texts.append(text)
      }
      let seconds = Double(sound.count) / 16_000
      lines.append("\(name): \(String(format: "%.0f", seconds)) s of speech read in \(spent) ms (\(String(format: "%.1f", seconds * 1000 / Double(max(spent, 1)))) times real time)")
      lines.append(texts.joined(separator: " "))
    }
    lines.append("After reading: \(Device.memoryLine())")

    step("loading the Romanian voice")
    let (_, voiceLoading) = try await timedThrowing { try engine.loadVoice() }
    let (audio, speaking) = await timed { engine.say("Bună seara! Mă bucur că ați venit la noi.") }
    lines.append("Voice loaded in \(voiceLoading) ms, one sentence made in \(speaking) ms")
    lines.append("With everything loaded: \(Device.memoryLine())")
    lines.append("Heat: \(heat())")
    step("playing the sentence")
    try await Sound.play(audio.samples, rate: audio.rate)
    canListen = true
    lines.append("The check finished.")
  }

  func listen() {
    guard let engine else { return }
    begin()
    Task {
      do {
        progress = Progress(label: "Speak now, in Romanian, Russian or English", part: nil)
        let sound = try await Sound.record(seconds: 6)
        progress = Progress(label: "Reading", part: nil)
        let (text, took) = await timed { engine.read(sound) }
        lines.append("You said (\(took) ms): \(text.isEmpty ? "nothing was understood" : text)")
        finish(nil)
      } catch {
        finish(error)
      }
    }
  }

  private func heat() -> String {
    switch ProcessInfo.processInfo.thermalState {
    case .nominal: return "normal"
    case .fair: return "slightly warm"
    case .serious: return "hot"
    case .critical: return "too hot"
    @unknown default: return "unknown"
    }
  }

  /// Runs work away from the screen's thread and says how many milliseconds it took.
  private func timed<T>(_ work: @escaping () -> T) async -> (T, Int) {
    await withCheckedContinuation { continuation in
      DispatchQueue.global(qos: .userInitiated).async {
        let start = DispatchTime.now().uptimeNanoseconds
        let value = work()
        continuation.resume(returning: (value, Int((DispatchTime.now().uptimeNanoseconds - start) / 1_000_000)))
      }
    }
  }

  private func timedThrowing<T>(_ work: @escaping () throws -> T) async throws -> (T, Int) {
    let (result, took) = await timed { Result { try work() } }
    return (try result.get(), took)
  }
}
