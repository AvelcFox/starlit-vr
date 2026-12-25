import Foundation
import SwiftUI
import UIKit
import WebKit

/// Embedded WKWebView host that supports both interactive 2D browsing and live snapshot streaming to the curved 3D VR screen.
final class BrowserScreenHost: NSObject, ObservableObject, WKNavigationDelegate {
    let webView: WKWebView
    @Published var currentURL: String = "https://www.youtube.com"
    @Published var canGoBack: Bool = false
    @Published var canGoForward: Bool = false
    @Published var isLoading: Bool = false

    var onSnapshot: ((UIImage) -> Void)?
    private var snapshotTimer: Timer?
    private var isTakingSnapshot = false

    override init() {
        let cfg = WKWebViewConfiguration()
        cfg.allowsInlineMediaPlayback = true
        cfg.mediaTypesRequiringUserActionForPlayback = []
        cfg.defaultWebpagePreferences.allowsContentJavaScript = true
        self.webView = WKWebView(frame: CGRect(x: 0, y: 0, width: 1280, height: 720), configuration: cfg)
        super.init()
        webView.navigationDelegate = self
        webView.isOpaque = true
        webView.backgroundColor = .black
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.customUserAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1"
    }

    func load(_ raw: String) {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        if !text.hasPrefix("http://") && !text.hasPrefix("https://") {
            if text.contains(".") && !text.contains(" ") {
                text = "https://" + text
            } else {
                let encoded = text.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? text
                text = "https://www.google.com/search?q=\(encoded)"
            }
        }
        guard let url = URL(string: text) else { return }
        currentURL = text
        webView.load(URLRequest(url: url))
    }

    func goBack() {
        if webView.canGoBack { webView.goBack() }
    }

    func goForward() {
        if webView.canGoForward { webView.goForward() }
    }

    func reload() {
        webView.reload()
    }

    func startSnapshotLoop() {
        stopSnapshotLoop()
        snapshotTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 12.0, repeats: true) { [weak self] _ in
            self?.captureSnapshot()
        }
    }

    func stopSnapshotLoop() {
        snapshotTimer?.invalidate()
        snapshotTimer = nil
    }

    private func captureSnapshot() {
        guard !isTakingSnapshot, webView.window != nil || webView.bounds.width > 0 else { return }
        isTakingSnapshot = true
        let cfg = WKSnapshotConfiguration()
        cfg.snapshotWidth = 960
        webView.takeSnapshot(with: cfg) { [weak self] image, _ in
            self?.isTakingSnapshot = false
            if let img = image {
                self?.onSnapshot?(img)
            }
        }
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        DispatchQueue.main.async {
            self.isLoading = true
            self.updateNavState()
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        DispatchQueue.main.async {
            self.isLoading = false
            self.updateNavState()
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        DispatchQueue.main.async {
            self.isLoading = false
            self.updateNavState()
        }
    }

    private func updateNavState() {
        canGoBack = webView.canGoBack
        canGoForward = webView.canGoForward
        if let u = webView.url?.absoluteString {
            currentURL = u
        }
    }
}

struct InteractiveBrowserRepresentable: UIViewRepresentable {
    let webView: WKWebView
    func makeUIView(context: Context) -> WKWebView { webView }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
}
