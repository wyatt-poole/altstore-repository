import SwiftUI
import UIKit
import WebKit
import UserNotifications

// SwiftUI wrapper. The WKWebView itself lives in WebController so it
// survives SwiftUI redraws.
struct WebView: UIViewRepresentable {
    let controller: WebController

    func makeUIView(context: Context) -> WKWebView { controller.webView }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
}

@MainActor
final class WebController: NSObject, ObservableObject {
    let server: URL
    let webView: WKWebView

    @Published var isOffline = false
    @Published var showSettings = false

    private let refresh = UIRefreshControl()
    private var askedForBadges = false
    private var triedCacheFallback = false

    init(server: URL) {
        self.server = server

        let config = WKWebViewConfiguration()
        // Default store = cookies, localStorage and the HTTP cache persist between launches.
        config.websiteDataStore = .default()
        config.allowsInlineMediaPlayback = true

        // Let the page know it's running inside the app.
        let flag = WKUserScript(source: "window.nativeShell = true;",
                                injectionTime: .atDocumentStart,
                                forMainFrameOnly: true)
        config.userContentController.addUserScript(flag)

        webView = WKWebView(frame: .zero, configuration: config)
        super.init()

        // Message handler goes through a weak proxy, otherwise the content
        // controller keeps this object alive forever.
        config.userContentController.add(WeakMessageProxy(self), name: "native")

        setUpLooks()
        setUpGestures()

        webView.navigationDelegate = self
        webView.uiDelegate = self
        load(server)
    }

    // MARK: Setup

    private func setUpLooks() {
        // Same color as the page everywhere, so overscroll and loading never flash white.
        webView.isOpaque = false
        webView.backgroundColor = .plannerBackground
        webView.underPageBackgroundColor = .plannerBackground
        webView.scrollView.backgroundColor = .plannerBackground

        // The page draws under the notch itself via viewport-fit=cover.
        webView.scrollView.contentInsetAdjustmentBehavior = .never

        // Vertical bounce stays on (pull-to-refresh needs it), sideways bounce off.
        webView.scrollView.alwaysBounceHorizontal = false
        webView.allowsBackForwardNavigationGestures = false
        webView.allowsLinkPreview = false

        refresh.tintColor = .plannerAccent
        refresh.addTarget(self, action: #selector(pulledToRefresh), for: .valueChanged)
        webView.scrollView.refreshControl = refresh
    }

    private func setUpGestures() {
        // Hidden settings: three-finger long press anywhere.
        let press = UILongPressGestureRecognizer(target: self, action: #selector(threeFingerPress(_:)))
        press.numberOfTouchesRequired = 3
        press.minimumPressDuration = 0.6
        press.cancelsTouchesInView = false
        press.delegate = self
        webView.addGestureRecognizer(press)
    }

    // MARK: Loading

    private func load(_ url: URL, cachePolicy: URLRequest.CachePolicy = .useProtocolCachePolicy) {
        webView.load(URLRequest(url: url, cachePolicy: cachePolicy, timeoutInterval: 15))
    }

    /// Retry button: reload the page we were on, or the start page if nothing loaded yet.
    func retry() {
        triedCacheFallback = false
        if let current = webView.url, current.host == server.host {
            load(current, cachePolicy: .reloadIgnoringLocalCacheData)
        } else {
            load(server, cachePolicy: .reloadIgnoringLocalCacheData)
        }
    }

    /// Called when the app comes back after more than a minute away.
    func reloadIfIdle() {
        guard !webView.isLoading else { return }
        if webView.url == nil || isOffline {
            retry()
        } else {
            webView.reload()
        }
    }

    @objc private func pulledToRefresh() {
        if webView.url == nil || isOffline {
            retry()
        } else {
            webView.reload()
        }
    }

    @objc private func threeFingerPress(_ gesture: UILongPressGestureRecognizer) {
        if gesture.state == .began {
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            showSettings = true
        }
    }

    // MARK: JS bridge

    /// window.webkit.messageHandlers.native.postMessage({type: ..., ...})
    fileprivate func handleMessage(_ body: Any) {
        guard let message = body as? [String: Any],
              let type = message["type"] as? String
        else { return }

        switch type {
        case "haptic":
            haptic(message["style"] as? String ?? "light")

        case "open":
            if let text = message["url"] as? String, let url = URL(string: text) {
                UIApplication.shared.open(url)
            }

        case "badge":
            // JS numbers arrive as NSNumber.
            let count = (message["count"] as? NSNumber)?.intValue ?? 0
            setBadge(max(0, count))

        default:
            break
        }
    }

    private func haptic(_ style: String) {
        switch style {
        case "medium":
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        case "success":
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        case "warning":
            UINotificationFeedbackGenerator().notificationOccurred(.warning)
        default:
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        }
    }

    /// Asks for badge permission the first time the page sets a badge.
    private func setBadge(_ count: Int) {
        let center = UNUserNotificationCenter.current()
        let apply = {
            center.setBadgeCount(count) { _ in }
        }
        if askedForBadges {
            apply()
            return
        }
        askedForBadges = true
        center.requestAuthorization(options: [.badge]) { granted, _ in
            if granted { apply() }
        }
    }

    // MARK: Helpers

    /// True for links that should leave the app: other hosts, or non-web schemes
    /// like mailto:, tel: or another app's own URL scheme.
    private func opensExternally(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased() else { return false }
        if scheme == "about" || scheme == "data" || scheme == "blob" { return false }
        if scheme != "http" && scheme != "https" { return true }
        return url.host?.lowercased() != server.host?.lowercased()
    }

    private func finishedLoading() {
        refresh.endRefreshing()
    }

    private func failedLoading(_ error: Error) {
        refresh.endRefreshing()
        let nsError = error as NSError

        // Cancelled loads (a new navigation started) are not real failures.
        if nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled { return }
        // "Frame load interrupted" happens when we hand a link to another app.
        if nsError.domain == "WebKitErrorDomain" && nsError.code == 102 { return }

        isOffline = true

        // Nothing on screen yet (cold start with the server off): try WebKit's
        // HTTP cache once, so the last copy of the page shows if there is one.
        if webView.url == nil || webView.backForwardList.currentItem == nil, !triedCacheFallback {
            triedCacheFallback = true
            load(server, cachePolicy: .returnCacheDataDontLoad)
        }
    }
}

// MARK: - Navigation

extension WebController: WKNavigationDelegate {
    func webView(_ webView: WKWebView,
                 decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = navigationAction.request.url else {
            decisionHandler(.allow)
            return
        }
        // Only top-level navigations leave the app; iframes and resources load normally.
        let isMainFrame = navigationAction.targetFrame?.isMainFrame ?? true
        if isMainFrame && opensExternally(url) {
            UIApplication.shared.open(url)
            decisionHandler(.cancel)
            return
        }
        decisionHandler(.allow)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        // A cache fallback load "succeeds" too, so only clear the banner on a real load.
        if !triedCacheFallback { isOffline = false }
        triedCacheFallback = false
        finishedLoading()
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        failedLoading(error)
    }

    func webView(_ webView: WKWebView,
                 didFailProvisionalNavigation navigation: WKNavigation!,
                 withError error: Error) {
        failedLoading(error)
    }

    // If iOS kills the web content process in the background, bring the page back.
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        webView.reload()
    }
}

// MARK: - target=_blank and window.open

extension WebController: WKUIDelegate {
    func webView(_ webView: WKWebView,
                 createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction,
                 windowFeatures: WKWindowFeatures) -> WKWebView? {
        // No popups in the shell: same-host links load here, others open outside.
        if let url = navigationAction.request.url {
            if opensExternally(url) {
                UIApplication.shared.open(url)
            } else {
                webView.load(navigationAction.request)
            }
        }
        return nil
    }
}

// MARK: - Gesture

extension WebController: UIGestureRecognizerDelegate {
    // Let the three-finger press run alongside the web view's own gestures.
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        true
    }
}

// MARK: - Weak message proxy

@MainActor
private final class WeakMessageProxy: NSObject, WKScriptMessageHandler {
    weak var target: WebController?

    init(_ target: WebController) {
        self.target = target
    }

    func userContentController(_ userContentController: WKUserContentController,
                               didReceive message: WKScriptMessage) {
        target?.handleMessage(message.body)
    }
}
