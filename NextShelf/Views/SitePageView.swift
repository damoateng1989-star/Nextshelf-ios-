import SwiftUI
import WebKit

/// Today, Cinema and Learn come from the live site (the hybrid approach, Nov 22 2026).
///
/// Setups, Watchlist, Record and Alerts stay native. These three sections
/// change most often on the web, so the app shows them straight from
/// nextshelfapp.com and every web change reaches the app without a new
/// build. The page loads with `?embed=ios`, which tells the site to hide
/// its own top bar, sidebar and bottom tabs (the app's tab bar replaces
/// them). The flag is kept for the session, so links inside the page stay
/// embedded too.
struct SitePageView: View {
    let title: String
    /// Path on the site, optionally with a fragment: "/app#today", "/learn".
    let path: String

    @State private var reloadToken = 0
    @State private var isLoading = true

    var body: some View {
        ZStack {
            SiteWebView(path: path, reloadToken: reloadToken, isLoading: $isLoading)
            if isLoading {
                ProgressView()
                    .controlSize(.large)
            }
        }
        .background(NSColor.paper)
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    reloadToken += 1
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .accessibilityLabel("Reload")
            }
        }
    }
}

/// A WKWebView signed in with the app's session.
///
/// Same cookie hand-off as `TickerWebView`: the API client signs in through
/// URLSession's shared cookie storage, and a WKWebView keeps its own
/// store, so the session cookie is copied in before the first load.
/// Without it the page would load signed out.
struct SiteWebView: UIViewRepresentable {
    let path: String
    var reloadToken: Int = 0
    @Binding var isLoading: Bool

    /// "/app#today" → https://nextshelfapp.com/app?embed=ios#today
    /// "/app?shelf=NVDA#today" → https://nextshelfapp.com/app?shelf=NVDA&embed=ios#today
    static func url(for path: String) -> URL {
        let parts = path.split(separator: "#", maxSplits: 1).map(String.init)
        let pathAndQuery = (parts.first ?? "/").split(separator: "?", maxSplits: 1).map(String.init)
        var components = URLComponents(url: APIClient.baseURL, resolvingAgainstBaseURL: false)!
        components.path = pathAndQuery.first ?? "/"
        var items: [URLQueryItem] = []
        if pathAndQuery.count > 1 {
            items = URLComponents(string: "?" + pathAndQuery[1])?.queryItems ?? []
        }
        items.append(URLQueryItem(name: "embed", value: "ios"))
        components.queryItems = items
        if parts.count > 1 { components.fragment = parts[1] }
        return components.url ?? APIClient.baseURL
    }

    func makeCoordinator() -> Coordinator { Coordinator(isLoading: $isLoading) }

    func makeUIView(context: Context) -> WKWebView {
        // Dec 12 (owner: "faster chart opening"): a page started in advance (SitePreloader) is
        // shown as-is instead of loading the whole app again from the start.
        let preloaded = SitePreloader.shared.take(path: path)
        let webView = preloaded ?? WebShared.makeWebView()
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        webView.bridge.handler = context.coordinator
        webView.allowsBackForwardNavigationGestures = true
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.backgroundColor = .clear

        let refresh = UIRefreshControl()
        refresh.addTarget(context.coordinator, action: #selector(Coordinator.pulledToRefresh(_:)), for: .valueChanged)
        webView.scrollView.refreshControl = refresh

        context.coordinator.webView = webView
        context.coordinator.lastReloadToken = reloadToken
        if let preloaded {
            let busy = preloaded.isLoading
            DispatchQueue.main.async { self.isLoading = busy }
        } else {
            Self.load(path: path, into: webView)
        }
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        if context.coordinator.lastReloadToken != reloadToken {
            context.coordinator.lastReloadToken = reloadToken
            Self.load(path: path, into: webView)
        }
    }

    /// Copies the app's session cookie into the web view's store, then loads the page.
    static func load(path: String, into webView: WKWebView) {
        let target = Self.url(for: path)
        let store = webView.configuration.websiteDataStore.httpCookieStore
        let shared = HTTPCookieStorage.shared.cookies ?? []
        let group = DispatchGroup()
        for cookie in shared {
            group.enter()
            store.setCookie(cookie) { group.leave() }
        }
        group.notify(queue: .main) {
            webView.load(URLRequest(url: target))
        }
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate, NativeBridgeHandler {
        @Binding var isLoading: Bool
        weak var webView: WKWebView?
        var lastReloadToken = 0

        init(isLoading: Binding<Bool>) {
            _isLoading = isLoading
        }

        @objc func pulledToRefresh(_ sender: UIRefreshControl) {
            webView?.reload()
        }

        private func setLoading(_ value: Bool) {
            DispatchQueue.main.async {
                self.isLoading = value
                if !value { self.webView?.scrollView.refreshControl?.endRefreshing() }
            }
        }

        func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
            setLoading(true)
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            setLoading(false)
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            setLoading(false)
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            setLoading(false)
        }

        /// NextShelf pages stay in the app. A top-level link to anywhere else
        /// (a broker, a news story) opens in Safari. Embedded frames, such as
        /// the Cinema player, always load in place.
        func webView(_ webView: WKWebView,
                     decidePolicyFor navigationAction: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            guard let url = navigationAction.request.url else { return decisionHandler(.allow) }
            let isMainFrame = navigationAction.targetFrame?.isMainFrame ?? true
            if !isMainFrame || Self.isOwnSite(url) || url.scheme == "about" || url.scheme == "blob" || url.scheme == "data" {
                return decisionHandler(.allow)
            }
            if url.scheme == "http" || url.scheme == "https" || url.scheme == "mailto" || url.scheme == "tel" {
                UIApplication.shared.open(url)
            }
            decisionHandler(.cancel)
        }

        /// Links with target="_blank": our own pages load here, others go to Safari.
        func webView(_ webView: WKWebView,
                     createWebViewWith configuration: WKWebViewConfiguration,
                     for navigationAction: WKNavigationAction,
                     windowFeatures: WKWindowFeatures) -> WKWebView? {
            if let url = navigationAction.request.url {
                if Self.isOwnSite(url) {
                    webView.load(URLRequest(url: url))
                } else {
                    UIApplication.shared.open(url)
                }
            }
            return nil
        }

        /// Dec 12 (owner: "Share chart works natively"): the page's Share chart, Download and
        /// Copy buttons call into the app, which answers with the iPhone share sheet and clipboard.
        func bridge(_ body: [String: Any]) {
            let type = body["type"] as? String ?? ""
            switch type {
            case "copy":
                if let text = body["text"] as? String, !text.isEmpty {
                    UIPasteboard.general.string = text
                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                }
            case "share":
                var items: [Any] = []
                if let b64 = body["image"] as? String,
                   let comma = b64.firstIndex(of: ","),
                   let data = Data(base64Encoded: String(b64[b64.index(after: comma)...])),
                   let image = UIImage(data: data) {
                    items.append(image)
                }
                if let text = body["text"] as? String, !text.isEmpty { items.append(text) }
                if let link = body["url"] as? String, let url = URL(string: link) { items.append(url) }
                guard !items.isEmpty, let host = webView else { return }
                let sheet = UIActivityViewController(activityItems: items, applicationActivities: nil)
                sheet.popoverPresentationController?.sourceView = host
                sheet.popoverPresentationController?.sourceRect = CGRect(x: host.bounds.midX, y: host.bounds.maxY - 80, width: 1, height: 1)
                Self.topController(from: host)?.present(sheet, animated: true)
            default:
                break
            }
        }

        static func topController(from view: UIView) -> UIViewController? {
            var top = view.window?.rootViewController
            while let next = top?.presentedViewController { top = next }
            return top
        }

        static func isOwnSite(_ url: URL) -> Bool {
            guard let host = url.host?.lowercased(), let own = APIClient.baseURL.host?.lowercased() else { return false }
            return host == own || host == "www." + own
        }
    }
}


// MARK: - Shared web plumbing (Dec 12)

/// Receives messages the page posts with `window.webkit.messageHandlers.nsNative.postMessage({...})`.
protocol NativeBridgeHandler: AnyObject {
    func bridge(_ body: [String: Any])
}

/// The message handler the page talks to. The web view's content controller keeps it alive;
/// it only points weakly at whoever is showing the page, so nothing is retained in a loop.
final class NativeBridge: NSObject, WKScriptMessageHandler {
    weak var handler: NativeBridgeHandler?

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any] else { return }
        DispatchQueue.main.async { self.handler?.bridge(body) }
    }
}

/// A web view that carries its bridge, so a preloaded page can be handed to a new screen.
final class NSWebView: WKWebView {
    let bridge = NativeBridge()
}

enum WebShared {
    /// One web content process for every NextShelf page, so the app's code and styles stay warm between screens.
    static let processPool = WKProcessPool()

    static func makeWebView() -> NSWebView {
        let config = WKWebViewConfiguration()
        config.processPool = processPool
        config.websiteDataStore = .default()
        // Cinema: films play inside the page, and start when the member taps play.
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        let controller = WKUserContentController()
        config.userContentController = controller
        let webView = NSWebView(frame: .zero, configuration: config)
        controller.add(webView.bridge, name: "nsNative")
        return webView
    }
}

/// Starts a page before the member taps through to it (the full Shelf Card from the native card),
/// so the chart is already loading — often already drawn — when the screen opens.
final class SitePreloader {
    static let shared = SitePreloader()
    private var pages: [(path: String, view: NSWebView, at: Date)] = []

    func preload(path: String) {
        DispatchQueue.main.async {
            self.pages.removeAll { Date().timeIntervalSince($0.at) > 120 }
            guard !self.pages.contains(where: { $0.path == path }) else { return }
            let view = WebShared.makeWebView()
            view.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
            SiteWebView.load(path: path, into: view)
            self.pages.append((path: path, view: view, at: Date()))
            if self.pages.count > 2 { self.pages.removeFirst() }
        }
    }

    /// Hands over a page started in the last two minutes, or nil.
    func take(path: String) -> NSWebView? {
        guard let i = pages.firstIndex(where: { $0.path == path }) else { return nil }
        let page = pages.remove(at: i)
        return Date().timeIntervalSince(page.at) <= 120 ? page.view : nil
    }
}
