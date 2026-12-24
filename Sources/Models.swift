import CryptoKit
import Foundation

struct CheckError: LocalizedError {
  let message: String
  var errorDescription: String? { message }
}

/// The speech model's files, downloaded once and compared with a known checksum.
enum Models {
  struct File {
    let name: String
    let sum: String
  }

  private static let source =
    "https://huggingface.co/csukuangfj/sherpa-onnx-nemo-parakeet-tdt-0.6b-v3-int8/resolve/main/"
  static let files = [
    File(name: "encoder.int8.onnx", sum: "75746d7d8c3c386eb12e4a853f97bc821c577f2635aba078777ed3466c5dfd2f"),
    File(name: "decoder.int8.onnx", sum: "0222a86147299d4dee90edf95b6d13827edb42ad8b7c9cf0b2582f030937c0b5"),
    File(name: "joiner.int8.onnx", sum: "cbd02f3696e9944970111fb439d9c3fd365a80374565f13f2b9c7007d253fc98"),
    File(name: "tokens.txt", sum: "d58544679ea4bc6ac563d1f545eb7d474bd6cfa467f0a6e2c1dc1c7d37e3c35d"),
  ]

  static func folder() throws -> URL {
    var folder = try FileManager.default.url(
      for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true
    ).appendingPathComponent("speech", isDirectory: true)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    var values = URLResourceValues()
    values.isExcludedFromBackup = true
    try folder.setResourceValues(values)
    return folder
  }

  /// A file is moved into place only after its checksum matched, so one that is there is whole.
  static func fetch(report: @escaping (String, Double?) -> Void) async throws -> URL {
    let folder = try folder()
    for file in files {
      let target = folder.appendingPathComponent(file.name)
      if FileManager.default.fileExists(atPath: target.path) { continue }
      let temporary = try await download(URL(string: source + file.name)!) { report("Downloading \(file.name)", $0) }
      defer { try? FileManager.default.removeItem(at: temporary) }
      report("Checking \(file.name)", nil)
      guard try sha256(temporary) == file.sum else {
        throw CheckError(message: "\(file.name) did not match its checksum")
      }
      try FileManager.default.moveItem(at: temporary, to: target)
    }
    return folder
  }

  private static func download(_ url: URL, progress: @escaping (Double) -> Void) async throws -> URL {
    var watcher: NSKeyValueObservation?
    defer { watcher?.invalidate() }
    return try await withCheckedThrowingContinuation { continuation in
      let task = URLSession.shared.downloadTask(with: url) { file, response, error in
        guard let file, (response as? HTTPURLResponse)?.statusCode == 200 else {
          continuation.resume(throwing: error ?? CheckError(message: "Could not download \(url.lastPathComponent)"))
          return
        }
        // The system deletes its own file as soon as this returns.
        let kept = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        do {
          try FileManager.default.moveItem(at: file, to: kept)
          continuation.resume(returning: kept)
        } catch {
          continuation.resume(throwing: error)
        }
      }
      watcher = task.progress.observe(\.fractionCompleted) { value, _ in progress(value.fractionCompleted) }
      task.resume()
    }
  }

  private static func sha256(_ url: URL) throws -> String {
    let handle = try FileHandle(forReadingFrom: url)
    defer { try? handle.close() }
    var hash = SHA256()
    while try autoreleasepool(invoking: {
      guard let part = try handle.read(upToCount: 4_194_304), !part.isEmpty else { return false }
      hash.update(data: part)
      return true
    }) {}
    return hash.finalize().map { String(format: "%02x", $0) }.joined()
  }
}
