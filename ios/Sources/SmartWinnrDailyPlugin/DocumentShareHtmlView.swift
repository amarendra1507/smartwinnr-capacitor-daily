import UIKit
import WebKit

/// Renders an HTML sharable resource inside the DocumentShare layout — the
/// HTML-package parallel to `DocumentSharePdfView` / `DocumentShareVideoView`.
///
/// An HTML resource is an uploaded zip extracted to the LMS bucket; `url` points
/// at its served `index.html`. It is loaded top-level in a `WKWebView` with
/// scripts and inline/autoplay media enabled (matching the web app's sandboxed
/// iframe: allow-scripts / allow-forms / allow-popups / allow-presentation).
///
/// Main-frame navigation is kept on the package's host so a link inside the
/// content can't navigate the presenter away mid-call; sub-frames (embedded
/// players etc.) and sub-resources are unrestricted. `target=_blank` links on
/// the same host open in place, since there is no second window to pop.
///
/// Load failures are reported via `onLoadError`. Call `finalizeContent()` on
/// resource switch / call end.
final class DocumentShareHtmlView: UIView, WKNavigationDelegate, WKUIDelegate {

    // MARK: - Public callbacks

    var onLoaded: (() -> Void)?
    var onLoadError: ((String) -> Void)?

    // MARK: - Inputs

    private let url: URL

    // MARK: - UI

    private var webView: WKWebView?
    private let spinner = UIActivityIndicatorView(style: .large)
    private let errorLabel = UILabel()

    // MARK: - State

    private var didFinalize = false

    // MARK: - Init

    init(url: URL) {
        self.url = url
        super.init(frame: .zero)
        backgroundColor = .white
        setupUI()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        teardown()
    }

    // MARK: - UI setup

    private func setupUI() {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        config.preferences.javaScriptCanOpenWindowsAutomatically = true

        let web = WKWebView(frame: bounds, configuration: config)
        web.translatesAutoresizingMaskIntoConstraints = false
        web.backgroundColor = .white
        web.isOpaque = true
        web.navigationDelegate = self
        web.uiDelegate = self
        web.scrollView.contentInsetAdjustmentBehavior = .never
        addSubview(web)
        self.webView = web

        spinner.translatesAutoresizingMaskIntoConstraints = false
        spinner.color = CallStyle.theme.primary
        spinner.hidesWhenStopped = true
        addSubview(spinner)

        errorLabel.translatesAutoresizingMaskIntoConstraints = false
        errorLabel.textColor = CallTheme.textDark
        errorLabel.font = UIFont.systemFont(ofSize: 14, weight: .medium)
        errorLabel.textAlignment = .center
        errorLabel.numberOfLines = 0
        errorLabel.isHidden = true
        addSubview(errorLabel)

        NSLayoutConstraint.activate([
            web.topAnchor.constraint(equalTo: topAnchor),
            web.leadingAnchor.constraint(equalTo: leadingAnchor),
            web.trailingAnchor.constraint(equalTo: trailingAnchor),
            web.bottomAnchor.constraint(equalTo: bottomAnchor),

            spinner.centerXAnchor.constraint(equalTo: centerXAnchor),
            spinner.centerYAnchor.constraint(equalTo: centerYAnchor),

            errorLabel.centerXAnchor.constraint(equalTo: centerXAnchor),
            errorLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
            errorLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 24),
            errorLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -24),
        ])
    }

    // MARK: - Loading

    func load() {
        guard let web = webView else { return }
        errorLabel.isHidden = true
        spinner.startAnimating()
        web.load(URLRequest(url: url))
    }

    // MARK: - WKNavigationDelegate

    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
    ) {
        // Sub-frames (embedded players, widgets) are the package's own business.
        guard navigationAction.targetFrame?.isMainFrame ?? true else {
            decisionHandler(.allow)
            return
        }
        decisionHandler(isAllowedMainFrameURL(navigationAction.request.url) ? .allow : .cancel)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        spinner.stopAnimating()
        onLoaded?()
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        handleNavigationError(error)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        handleNavigationError(error)
    }

    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationResponse: WKNavigationResponse,
        decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void
    ) {
        if navigationResponse.isForMainFrame,
           let http = navigationResponse.response as? HTTPURLResponse,
           http.statusCode >= 400 {
            decisionHandler(.cancel)
            showError("Content failed to load (HTTP \(http.statusCode))")
            return
        }
        decisionHandler(.allow)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        // The web content process can be killed under memory pressure; reload
        // rather than leaving a blank pane.
        guard !didFinalize else { return }
        webView.reload()
    }

    // MARK: - WKUIDelegate

    /// `target=_blank` / `window.open`: there is no second window in the call UI,
    /// so open allowed links in place instead of dropping them silently.
    func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        if navigationAction.targetFrame == nil,
           let target = navigationAction.request.url,
           isAllowedMainFrameURL(target) {
            webView.load(URLRequest(url: target))
        }
        return nil
    }

    // MARK: - Helpers

    /// Main-frame navigation stays on the package's host (plus non-network
    /// schemes the page may use internally).
    private func isAllowedMainFrameURL(_ target: URL?) -> Bool {
        guard let target = target else { return false }
        let scheme = target.scheme?.lowercased() ?? ""
        if scheme == "about" || scheme == "blob" || scheme == "data" { return true }
        guard scheme == "http" || scheme == "https" else { return false }
        return target.host?.lowercased() == url.host?.lowercased()
    }

    private func handleNavigationError(_ error: Error) {
        let nsError = error as NSError
        // A cancelled navigation (our own policy .cancel, or a superseded load)
        // is not a content failure.
        if nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled { return }
        if nsError.domain == "WebKitErrorDomain" && nsError.code == 102 { return } // frame load interrupted
        showError(error.localizedDescription)
    }

    // MARK: - Lifecycle

    /// Called on resource switch / call end. Stops loading and tears down the
    /// web view (stopping any media the page is playing).
    func finalizeContent() {
        if didFinalize { return }
        didFinalize = true
        teardown()
    }

    private func teardown() {
        guard let web = webView else { return }
        web.stopLoading()
        web.navigationDelegate = nil
        web.uiDelegate = nil
        // Blank the page so audio/video inside it stops immediately.
        web.loadHTMLString("", baseURL: nil)
        web.removeFromSuperview()
        webView = nil
    }

    // MARK: - Error

    private func showError(_ message: String) {
        spinner.stopAnimating()
        // Translated headline over the raw detail; the raw message is still
        // what goes to `onLoadError`.
        errorLabel.attributedText = DocumentShareErrorText.make(
            title: L10n("We couldn\u{2019}t load this content"),
            detail: message,
            titleColor: CallTheme.textDark,
            detailColor: CallTheme.textMuted
        )
        errorLabel.isHidden = false
        onLoadError?(message)
    }
}
