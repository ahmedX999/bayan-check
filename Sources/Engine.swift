import AVFoundation
import Foundation
import SherpaOnnx

/// The same speech model and Romanian voice the service runs, with the same settings.
final class Engine {
  private let recognizer: SherpaOnnxOfflineRecognizer
  private var voice: SherpaOnnxOfflineTtsWrapper?

  init(folder: URL) {
    let path = { (name: String) in folder.appendingPathComponent(name).path }
    let model = sherpaOnnxOfflineModelConfig(
      tokens: path("tokens.txt"),
      transducer: sherpaOnnxOfflineTransducerModelConfig(
        encoder: path("encoder.int8.onnx"), decoder: path("decoder.int8.onnx"), joiner: path("joiner.int8.onnx")),
      numThreads: 2,
      modelType: "nemo_transducer")
    var config = sherpaOnnxOfflineRecognizerConfig(featConfig: sherpaOnnxFeatureConfig(), modelConfig: model)
    recognizer = SherpaOnnxOfflineRecognizer(config: &config)
  }

  func read(_ samples: [Float]) -> String { recognizer.decode(samples: samples).text }

  func loadVoice() throws {
    guard let folder = Bundle.main.url(forResource: "voice", withExtension: nil) else {
      throw CheckError(message: "The voice is missing from the app")
    }
    let vits = sherpaOnnxOfflineTtsVitsModelConfig(
      model: folder.appendingPathComponent("ro_RO-mihai-medium.onnx").path,
      tokens: folder.appendingPathComponent("tokens.txt").path,
      dataDir: folder.appendingPathComponent("espeak-ng-data").path)
    var config = sherpaOnnxOfflineTtsConfig(model: sherpaOnnxOfflineTtsModelConfig(vits: vits, numThreads: 2))
    let made = SherpaOnnxOfflineTtsWrapper(config: &config)
    guard made.tts != nil else { throw CheckError(message: "The voice did not load") }
    voice = made
  }

  func say(_ text: String) -> (samples: [Float], rate: Double) {
    guard let voice else { return ([], 1) }
    let audio = voice.generate(text: text)
    return (audio.samples, Double(audio.sampleRate))
  }
}

enum Sound {
  static func read(_ url: URL) throws -> [Float] {
    let file = try AVAudioFile(forReading: url)
    guard file.processingFormat.sampleRate == 16_000,
      let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length))
    else { throw CheckError(message: "Unexpected sound format") }
    try file.read(into: buffer)
    guard let channel = buffer.floatChannelData?[0] else { return [] }
    return Array(UnsafeBufferPointer(start: channel, count: Int(buffer.frameLength)))
  }

  static func play(_ samples: [Float], rate: Double) async throws {
    try AVAudioSession.sharedInstance().setCategory(.playback)
    try AVAudioSession.sharedInstance().setActive(true)
    guard !samples.isEmpty,
      let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1),
      let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count)),
      let channel = buffer.floatChannelData?[0]
    else { return }
    buffer.frameLength = AVAudioFrameCount(samples.count)
    for (index, sample) in samples.enumerated() { channel[index] = sample }
    let engine = AVAudioEngine()
    let player = AVAudioPlayerNode()
    engine.attach(player)
    engine.connect(player, to: engine.mainMixerNode, format: format)
    try engine.start()
    player.scheduleBuffer(buffer, completionHandler: nil)
    player.play()
    try await Task.sleep(nanoseconds: UInt64((Double(samples.count) / rate + 0.3) * 1_000_000_000))
    engine.stop()
  }
}

/// Records until told to stop, or for twenty seconds at most.
@MainActor
final class Recorder {
  private var recorder: AVAudioRecorder?
  private let url = FileManager.default.temporaryDirectory.appendingPathComponent("said.wav")

  func start() async throws {
    guard await AVAudioApplication.requestRecordPermission() else {
      throw CheckError(message: "The microphone is not allowed. Allow it in Settings.")
    }
    let session = AVAudioSession.sharedInstance()
    try session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker])
    try session.setActive(true)
    let made = try AVAudioRecorder(url: url, settings: [
      AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 16_000, AVNumberOfChannelsKey: 1,
      AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false,
    ])
    guard made.record(forDuration: 20) else { throw CheckError(message: "Recording did not start") }
    recorder = made
  }

  func stop() throws -> [Float] {
    recorder?.stop()
    recorder = nil
    defer { try? FileManager.default.removeItem(at: url) }
    return try Sound.read(url)
  }
}
