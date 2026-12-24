import SwiftUI
import WebKit

/// Translation on the phone, with the models Firefox uses to translate pages. The
/// engine is made for browsers, so it runs in a web view that is never seen and
/// reads its files from the app itself: nothing goes over the network.
@MainActor
final class Translator: NSObject, WKURLSchemeHandler, WKNavigationDelegate {
  private static let scheme = "bayan-files"
  private(set) var view: WKWebView!
  private var opening: CheckedContinuation<Void, Error>?
  private(set) var megabytes: Int?

  override init() {
    super.init()
    let configuration = WKWebViewConfiguration()
    configuration.setURLSchemeHandler(self, forURLScheme: Self.scheme)
    view = WKWebView(frame: .zero, configuration: configuration)
    view.navigationDelegate = self
  }

  func start() async throws {
    if megabytes != nil { return }
    try await withCheckedThrowingContinuation { continuation in
      opening = continuation
      view.load(URLRequest(url: URL(string: "\(Self.scheme)://app/index.html")!))
    }
    let bytes = try await view.callAsyncJavaScript("return await start()", arguments: [:], in: nil, contentWorld: .page)
    megabytes = ((bytes as? NSNumber)?.intValue ?? 0) / 1_048_576
  }

  func translate(_ text: String, from: String, to: String) async throws -> String {
    try await start()
    let answer = try await view.callAsyncJavaScript(
      "return translate(text, from, to)", arguments: ["text": text, "from": from, "to": to], in: nil, contentWorld: .page)
    guard let answer = answer as? String else { throw CheckError(message: "The translator gave no answer") }
    return answer
  }

  private func opened(_ result: Result<Void, Error>) {
    opening?.resume(with: result)
    opening = nil
  }

  func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { opened(.success(())) }
  func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { opened(.failure(error)) }
  func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
    opened(.failure(error))
  }
  func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
    megabytes = nil  // Loaded again at the next sentence.
    opened(.failure(CheckError(message: "iOS closed the translator")))
  }

  func webView(_ webView: WKWebView, start task: WKURLSchemeTask) {
    let types = ["html": "text/html", "js": "text/javascript", "wasm": "application/wasm"]
    guard let url = task.request.url,
      let folder = Bundle.main.url(forResource: "translate", withExtension: nil),
      let data = try? Data(contentsOf: folder.appendingPathComponent(url.path), options: .mappedIfSafe),
      let response = HTTPURLResponse(
        url: url, statusCode: 200, httpVersion: "HTTP/1.1",
        headerFields: [
          "Content-Type": types[url.pathExtension] ?? "application/octet-stream", "Content-Length": String(data.count),
        ])
    else {
      task.didFailWithError(URLError(.fileDoesNotExist))
      return
    }
    task.didReceive(response)
    task.didReceive(data)
    task.didFinish()
  }

  func webView(_ webView: WKWebView, stop task: WKURLSchemeTask) {}
}

/// iOS slows down a web view that is on no screen, so it sits behind the list.
struct TranslatorHost: UIViewRepresentable {
  let translator: Translator
  func makeUIView(context: Context) -> WKWebView { translator.view }
  func updateUIView(_ view: WKWebView, context: Context) {}
}
