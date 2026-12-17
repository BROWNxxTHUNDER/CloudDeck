import WebKit
import UIKit

/// Owns the single WKWebView that hosts Xbox Cloud Gaming and bridges JS <-> Swift.
final class WebController: NSObject, WKScriptMessageHandler, WKNavigationDelegate, WKUIDelegate {
    static let mobileUA = "Mozilla/5.0 (iPhone; CPU iPhone OS 17_5 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.5 Mobile/15E148 Safari/604.1"
    static let desktopUA = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.5 Safari/605.1.15"

    let webView: WKWebView
    var onMessage: (([String: Any]) -> Void)?
    private var lastCfgJSON = "{}"

    override init() {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        config.allowsAirPlayForMediaPlayback = true
        config.websiteDataStore = .default()
        let ucc = WKUserContentController()
        ucc.addUserScript(WKUserScript(source: InjectedJS.source,
                                       injectionTime: .atDocumentStart,
                                       forMainFrameOnly: true))
        config.userContentController = ucc

        webView = WKWebView(frame: .zero, configuration: config)
        super.init()

        ucc.add(self, name: "cd")
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.customUserAgent = Self.mobileUA
        webView.isOpaque = false
        webView.backgroundColor = .black
        webView.scrollView.backgroundColor = .black
        webView.scrollView.bounces = false
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.allowsBackForwardNavigationGestures = false
        if #available(iOS 16.4, *) { webView.isInspectable = true }
    }

    // MARK: Commands

    func load(_ url: URL) {
        webView.load(URLRequest(url: url))
    }

    func blank() {
        webView.load(URLRequest(url: URL(string: "about:blank")!))
    }

    func reload() { webView.reload() }

    func setDesktopLayout(_ on: Bool) {
        let ua = on ? Self.desktopUA : Self.mobileUA
        if webView.customUserAgent != ua {
            webView.customUserAgent = ua
            if webView.url != nil && webView.url?.absoluteString != "about:blank" { webView.reload() }
        }
    }

    func js(_ script: String) {
        webView.evaluateJavaScript(script, completionHandler: nil)
    }

    func setConfig(_ dict: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: dict),
              let json = String(data: data, encoding: .utf8) else { return }
        lastCfgJSON = json
        js("window.__cd && window.__cd.setCfg(\(json));")
    }

    func setVirtual(mask: Int, _ lx: Double, _ ly: Double, _ rx: Double, _ ry: Double) {
        js("window.__cd && window.__cd.v(\(mask),\(lx),\(ly),\(rx),\(ry));")
    }

    func screenshot() { js("window.__cd && window.__cd.shot();") }

    func clearWebsiteData(completion: @escaping () -> Void) {
        let store = WKWebsiteDataStore.default()
        store.fetchDataRecords(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes()) { records in
            store.removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(),
                             for: records, completionHandler: completion)
        }
    }

    // MARK: WKScriptMessageHandler

    func userContentController(_ userContentController: WKUserContentController,
                               didReceive message: WKScriptMessage) {
        guard let dict = message.body as? [String: Any] else { return }
        onMessage?(dict)
    }

    // MARK: WKNavigationDelegate

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        js("window.__cd && window.__cd.setCfg(\(lastCfgJSON));")
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        js("window.__cd && window.__cd.setCfg(\(lastCfgJSON));")
    }

    // MARK: WKUIDelegate

    /// Open target=_blank links in the same view.
    func webView(_ webView: WKWebView,
                 createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction,
                 windowFeatures: WKWindowFeatures) -> WKWebView? {
        if navigationAction.targetFrame == nil, let url = navigationAction.request.url {
            webView.load(URLRequest(url: url))
        }
        return nil
    }

    /// Grant microphone for party chat / voice.
    @available(iOS 15.0, *)
    func webView(_ webView: WKWebView,
                 requestMediaCapturePermissionFor origin: WKSecurityOrigin,
                 initiatedByFrame frame: WKFrameInfo,
                 type: WKMediaCaptureType,
                 decisionHandler: @escaping (WKPermissionDecision) -> Void) {
        decisionHandler(.grant)
    }

    func webView(_ webView: WKWebView,
                 runJavaScriptAlertPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo,
                 completionHandler: @escaping () -> Void) {
        completionHandler()
    }
}
