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
        NotificationCenter.default.addObserver(self, selector: #selector(audioInterrupted(_:)),
                                               name: AVAudioSession.interruptionNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(routeChanged(_:)),
                                               name: AVAudioSession.routeChangeNotification, object: nil)
    }

    @objc private func becameActive() {
        AudioSessionSetup.configure(recording: false)
        pitch.resumeIfNeeded()
        kickPageAudio()
    }

    /// A call, Siri or an alarm stops all audio; when it ends, turn the session back on and restart the page's sound.
    @objc private func audioInterrupted(_ note: Notification) {
        guard let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
              AVAudioSession.InterruptionType(rawValue: raw) == .ended else { return }
        AudioSessionSetup.configure(recording: false)
        pitch.resumeIfNeeded()
        kickPageAudio()
    }

    /// Headphones or Bluetooth connecting or disconnecting can leave the page's sound engine silent.
    @objc private func routeChanged(_ note: Notification) {
        guard let raw = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
              let reason = AVAudioSession.RouteChangeReason(rawValue: raw),
              reason == .newDeviceAvailable || reason == .oldDeviceUnavailable else { return }
        kickPageAudio()
    }

    /// Rebuild the page's Web Audio engine so sound plays again without a tap.
    private func kickPageAudio() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            self?.runJS("window.ndAudioKick&&window.ndAudioKick()")
        }
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any], let cmd = body["cmd"] as? String else { return }
        switch cmd {
        case "micStart":
            pitch.start { [weak self] state in
                self?.runJS("window.ndMicState&&window.ndMicState('\(state)')")
                self?.kickPageAudio()
            }
        case "micStop":
            pitch.stop()
            kickPageAudio()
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
    /// and starting to listen never changes the session, so the game's audio keeps playing
    /// at full volume. (The old .measurement mode made playback much quieter while listening.)
    static func configure(recording: Bool) {
        let session = AVAudioSession.sharedInstance()
        let options: AVAudioSession.CategoryOptions = [.defaultToSpeaker, .allowBluetoothA2DP, .mixWithOthers]
        do {
            if session.category != .playAndRecord || session.mode != .default || session.categoryOptions != options {
                try session.setCategory(.playAndRecord, mode: .default, options: options)
            }
            try session.setActive(true)
        } catch {
            print("Audio session error: \(error)")
        }
    }
}
