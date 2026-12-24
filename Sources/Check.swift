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
  @Published private(set) var recording = false
  let translator = Translator()
  private let recorder = Recorder()
  private let speaker = Speaker()
  private var engine: Engine?
  private var running: Task<Void, Never>?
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
    speaker.stop()
    canListen = false
    engine = nil
    lines = [
      "\(Device.model), iOS \(UIDevice.current.systemVersion), \(Device.megabytes(ProcessInfo.processInfo.physicalMemory)) MB of memory",
      "Before: \(Device.memoryLine())",
    ]
    running = Task {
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

    step("loading the translator")
    let loadStart = Date()
    try await translator.start()
    lines.append("Translator loaded in \(Self.milliseconds(since: loadStart)) ms, holding \(translator.megabytes ?? 0) MB of its own")
    for (text, from, to) in Self.samples {
      step("translating \(from) to \(to)")
      let start = Date()
      let answer = try await translator.translate(text, from: from, to: to)
      lines.append("\(from) to \(to), \(Self.milliseconds(since: start)) ms: \(answer)")
    }
    for language in Language.allCases {
      lines.append("iPhone voice, \(language.name): \(Speaker.voice(language)?.name ?? "none")")
    }
    lines.append("With the translator: \(Device.memoryLine())")
    lines.append("Heat: \(heat())")
    step("playing the sentence")
    try await Sound.play(audio.samples, rate: audio.rate)
    canListen = true
    lines.append("The check finished.")
  }

  private static let samples = [
    ("Bună seara! Mă bucur că ați venit la noi.", "ro", "ru"),
    ("Добрый вечер. Мы придем на ужин к семи.", "ru", "ro"),
    ("Good evening. We are coming for dinner at seven.", "en", "ro"),
    ("Would you like coffee or tea?", "en", "ru"),
    ("Venim la cină la ora șapte.", "ro", "en"),
    ("Можно мне стакан воды, пожалуйста?", "ru", "en"),
  ]

  private static func milliseconds(since start: Date) -> Int { Int(Date().timeIntervalSince(start) * 1000) }

  func startTalking() {
    begin()
    speaker.stop()
    Task {
      do {
        try await recorder.start()
        recording = true
      } catch {
        finish(error)
      }
    }
  }

  /// Reads what was said, translates it and speaks it.
  func stopTalking(into target: Language, aloud: Bool) {
    guard recording, let engine else { return }
    recording = false
    Task {
      do {
        let start = Date()
        let sound = try recorder.stop()
        progress = Progress(label: "Translating", part: nil)
        let (text, reading) = await timed { engine.read(sound).trimmingCharacters(in: .whitespacesAndNewlines) }
        guard !text.isEmpty else { throw CheckError(message: "nothing was understood") }
        let source = Language.of(text)
        lines.append("Said in \(source.name): \(text)")
        if source == target {
          lines.append("That is already \(target.name). Choose another language to translate into.")
        } else {
          let answer = try await translator.translate(text, from: source.rawValue, to: target.rawValue)
          lines.append("In \(target.name): \(answer)")
          lines.append("Read in \(reading) ms, translated \(Self.milliseconds(since: start)) ms after you stopped")
          if aloud { speaker.say(answer, in: target) }
        }
        finish(nil)
      } catch {
        finish(error)
      }
    }
  }

  /// Runs everything but the microphone and prints the results. Used by the build, on a simulated iPhone.
  func selfTest() async {
    run()
    await running?.value
    for line in lines { print("CHECK \(line)") }
    exit(canListen ? 0 : 1)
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
