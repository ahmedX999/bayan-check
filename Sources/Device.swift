import Foundation
import Speech
import Translation
import os

/// What this phone is, how much memory the app uses, and what Apple's own engines offer.
enum Device {
  static var model: String {
    var info = utsname()
    uname(&info)
    return withUnsafeBytes(of: &info.machine) { raw in
      String(decoding: raw.prefix(while: { $0 != 0 }), as: UTF8.self)
    }
  }

  static func megabytes(_ bytes: UInt64) -> Int { Int(bytes / 1_048_576) }

  /// The figure iOS itself compares with the app's limit, now and at its highest.
  static func footprint() -> (now: Int, peak: Int) {
    var info = task_vm_info_data_t()
    var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
    let result = withUnsafeMutablePointer(to: &info) { pointer in
      pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
        task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
      }
    }
    guard result == KERN_SUCCESS else { return (0, 0) }
    return (megabytes(info.phys_footprint), megabytes(UInt64(max(0, info.ledger_phys_footprint_peak))))
  }

  static func memoryLine() -> String {
    let used = footprint()
    return "\(used.now) MB used, \(used.peak) MB peak, \(megabytes(UInt64(os_proc_available_memory()))) MB left"
  }

  static func appleEngines() async -> [String] {
    var lines: [String] = []
    for id in ["en-US", "ro-RO", "ru-RU"] {
      let recognizer = SFSpeechRecognizer(locale: Locale(identifier: id))
      let state = recognizer == nil ? "no" : (recognizer!.supportsOnDeviceRecognition ? "on this phone" : "needs Apple's servers")
      lines.append("Apple speech \(id): \(state)")
    }
    if #available(iOS 26.0, *) {
      let wanted = ["en", "ro", "ru"]
      let transcriber = Set(await SpeechTranscriber.supportedLocales.compactMap { $0.language.languageCode?.identifier })
      let dictation = Set(await DictationTranscriber.supportedLocales.compactMap { $0.language.languageCode?.identifier })
      lines.append("Apple new transcriber: \(wanted.filter(transcriber.contains).joined(separator: " "))")
      lines.append("Apple new dictation: \(wanted.filter(dictation.contains).joined(separator: " "))")
    }
    if #available(iOS 18.0, *) {
      let availability = LanguageAvailability()
      for (from, to) in [("en", "ro"), ("en", "ru"), ("ro", "ru")] {
        let status = await availability.status(from: Locale.Language(identifier: from), to: Locale.Language(identifier: to))
        let word: String
        switch status {
        case .installed: word = "ready"
        case .supported: word = "yes, after a download"
        case .unsupported: word = "no"
        @unknown default: word = "unknown"
        }
        lines.append("Apple translation \(from)-\(to): \(word)")
      }
    }
    return lines
  }
}
