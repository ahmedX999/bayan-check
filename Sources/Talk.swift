import AVFoundation
import NaturalLanguage

enum Language: String, CaseIterable, Identifiable {
  case en, ro, ru
  var id: String { rawValue }
  var name: String {
    switch self {
    case .en: return "English"
    case .ro: return "Romanian"
    case .ru: return "Russian"
    }
  }

  /// The speech model writes down all three languages but does not say which one it heard.
  static func of(_ text: String) -> Language {
    let cyrillic = text.unicodeScalars.filter { (0x0400...0x04FF).contains($0.value) }.count
    if cyrillic * 2 > text.unicodeScalars.filter(\.properties.isAlphabetic).count { return .ru }
    let recognizer = NLLanguageRecognizer()
    recognizer.languageConstraints = [.english, .romanian]
    recognizer.processString(text)
    return recognizer.dominantLanguage == .romanian ? .ro : .en
  }
}

/// The iPhone's own voices.
@MainActor
final class Speaker {
  private let synthesizer = AVSpeechSynthesizer()

  static func voice(_ language: Language) -> AVSpeechSynthesisVoice? {
    AVSpeechSynthesisVoice.speechVoices()
      .filter { $0.language.hasPrefix(language.rawValue + "-") && !$0.voiceTraits.contains(.isNoveltyVoice) }
      .max { $0.quality.rawValue < $1.quality.rawValue }
  }

  func say(_ text: String, in language: Language) {
    guard let voice = Self.voice(language) else { return }
    let utterance = AVSpeechUtterance(string: text)
    utterance.voice = voice
    synthesizer.speak(utterance)
  }

  func stop() { synthesizer.stopSpeaking(at: .immediate) }
}
