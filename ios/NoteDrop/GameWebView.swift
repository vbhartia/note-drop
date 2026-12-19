import SwiftUI
import UIKit
import WebKit
import AVFoundation

/// Shows the Note Drop game (bundled web files, works offline) and connects it to native audio.
struct GameWebView: UIViewRepresentable {
    func makeCoordinator() -> Bridge { Bridge() }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []

        let content = WKUserContentController()
        content.add(context.coordinator, name: "nd")
        // App feel: no pinch zoom.
        let noZoom = WKUserScript(
            source: "var m=document.querySelector('meta[name=viewport]');if(m)m.setAttribute('content','width=device-width,initial-scale=1,maximum-scale=1,user-scalable=no');",
            injectionTime: .atDocumentEnd, forMainFrameOnly: true)
        content.addUserScript(noZoom)
        config.userContentController = content

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.backgroundColor = .clear
        webView.scrollView.bounces = false
        webView.scrollView.isScrollEnabled = false
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.navigationDelegate = context.coordinator
        if #available(iOS 16.4, *) {
            #if DEBUG
            webView.isInspectable = true
            #endif
        }
        context.coordinator.webView = webView

        if let url = Bundle.main.url(forResource: "index", withExtension: "html", subdirectory: "web") {
            webView.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
        }
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}
}

/// Messages between the game page and iOS.
/// Page -> app: {cmd: "micStart" | "micStop" | "print"}
/// App -> page: window.ndMicState("on" | "denied" | "error"), window.ndFrames([[pitchHz, clarity, level], ...])
final class Bridge: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
    weak var webView: WKWebView?
    private let pitch = PitchEngine()

    override init() {
        super.init()
        AudioSessionSetup.configure(recording: false)
        pitch.onFrames = { [weak self] frames in self?.sendFrames(frames) }
        NotificationCenter.default.addObserver(self, selector: #selector(becameActive),
                                               name: UIApplication.didBecomeActiveNotification, object: nil)
    }

    @objc private func becameActive() { pitch.resumeIfNeeded() }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any], let cmd = body["cmd"] as? String else { return }
        switch cmd {
        case "micStart":
            pitch.start { [weak self] state in
                self?.runJS("window.ndMicState&&window.ndMicState('\(state)')")
            }
        case "micStop":
            pitch.stop()
        case "highPass":
            pitch.highPass = (body["on"] as? Bool) ?? false
        case "print":
            printPage()
        default:
            break
        }
    }

    private func sendFrames(_ frames: [[Float]]) {
        let list = frames.map { f in
            "[\(String(format: "%.2f", f[0])),\(String(format: "%.4f", f[1])),\(String(format: "%.5f", f[2]))]"
        }.joined(separator: ",")
        runJS("window.ndFrames&&window.ndFrames([\(list)])")
    }

    private func runJS(_ script: String) {
        DispatchQueue.main.async { [weak self] in
            self?.webView?.evaluateJavaScript(script, completionHandler: nil)
        }
    }

    private func printPage() {
        guard let webView else { return }
        let controller = UIPrintInteractionController.shared
        controller.printFormatter = webView.viewPrintFormatter()
        controller.present(animated: true)
    }

    // Kids Category: never leave the app. Bundled files load; any outside link
    // (web, email, other apps) is blocked, so no parental gate is needed.
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        if let url = action.request.url, url.scheme != "file", url.scheme != "about" {
            decisionHandler(.cancel)
            return
        }
        decisionHandler(.allow)
    }
}

enum AudioSessionSetup {
    /// Play-and-record from launch: sound plays even with the silent switch on,
    /// and switching to listening never cuts the game's audio.
    static func configure(recording: Bool) {
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playAndRecord,
                                    mode: recording ? .measurement : .default,
                                    options: [.defaultToSpeaker, .allowBluetoothA2DP, .mixWithOthers])
            try session.setActive(true)
        } catch {
            print("Audio session error: \(error)")
        }
    }
}
