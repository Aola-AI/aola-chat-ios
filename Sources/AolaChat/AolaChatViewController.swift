import UIKit
import WebKit

/// A view controller that shows your business's chat.
///
/// Present it, push it, or embed it as a child. When a visitor taps an event or
/// product card, `onCardTap` is called on the main actor.
@MainActor
@available(iOSApplicationExtension, unavailable)
public final class AolaChatViewController: UIViewController {
    /// Called when the visitor taps a card in the chat.
    ///
    /// Return `true` if your app handled the tap, for example by opening its own
    /// screen. Return `false`, or leave this `nil`, and the card's web page opens
    /// outside the chat. It runs on the main actor.
    public var onCardTap: (@MainActor (AolaCard) -> Bool)?

    // MARK: Internal hooks (tests)

    internal private(set) var webView: WKWebView
    internal private(set) var isShowingRetry = false
    /// Opens a URL outside the chat. Replaced in tests.
    internal var openOutside: (URL) -> Void {
        get { _openOutside ?? { UIApplication.shared.open($0) } }
        set { _openOutside = newValue }
    }
    private var _openOutside: ((URL) -> Void)?
    /// Starts a load and returns its navigation. Replaced in tests.
    internal var performLoad: ((URLRequest) -> WKNavigation?)?
    /// Limits what the page can make the app do without a visitor tap.
    internal let actionGate = ActionGate()
    /// The page's messages that did not act, by the check that stopped them, so a
    /// test can say why a card did not arrive.
    internal struct DroppedMessages { var refused = 0, unreadable = 0, gated = 0 }
    internal private(set) var droppedMessages = DroppedMessages()

    private static let handlerName = "aola"
    /// The chat shown now, as given by the app.
    internal private(set) var slug: String
    internal private(set) var ref: String?
    internal private(set) var userToken: String?
    private var chatURL: URL?
    private let retryButton = UIButton(type: .system)
    private let scriptHandler: WeakScriptHandler
    private let bridge = BridgeReceiver()
    private let pageUI = PageUIDelegate()
    private var handlerInstalled = false
    /// A load started by `load()` has not committed a page yet.
    private var isLoadPending = false
    /// The navigation `load()` started; only its commit unhides the page.
    private var pendingNavigation: WKNavigation?
    /// The chat left the screen before its page finished, and the load was stopped:
    /// shown again, it loads again instead of staying blank.
    private var needsLoadWhenShown = false

    /// Creates a chat for the business with the given slug.
    ///
    /// - Parameters:
    ///   - slug: Your business's chat name, for example `"my-shop"`.
    ///   - ref: An optional label saying where in your app the chat was opened
    ///     (letters, digits, `_` and `-`, up to 40 characters). Defaults to `"ios"`.
    ///   - userToken: The signed-in customer's token from your server. A token that is not
    ///     JWT-shaped or is over 4096 bytes is ignored. `nil`, or an ignored token, signs no
    ///     one in: the chat opens as this device already has it. To sign a customer out, stop
    ///     passing the token and call `await AolaChat.signOut()`.
    public init(slug: String, ref: String? = nil, userToken: String? = nil) {
        self.slug = slug
        self.ref = ref
        self.userToken = userToken
        chatURL = ChatAddress.url(slug: slug, ref: ref, userToken: userToken, preferredLanguages: Locale.preferredLanguages)

        scriptHandler = WeakScriptHandler(bridge)
        webView = Self.makeWebView(handler: scriptHandler)
        handlerInstalled = true
        super.init(nibName: nil, bundle: nil)

        bridge.owner = self
        wire(webView)
        AolaChat.register(self)
    }

    /// Every chat web view is built here, so each has the same lockdown.
    private static func makeWebView(handler: WKScriptMessageHandler?) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = WKWebsiteDataStore.default()
        config.preferences.javaScriptCanOpenWindowsAutomatically = false
        if let handler { config.userContentController.add(handler, name: handlerName) }
        return WKWebView(frame: .zero, configuration: config)
    }

    /// Puts a new web view under this controller's policy.
    private func wire(_ webView: WKWebView) {
        webView.navigationDelegate = bridge
        // Creates no web view, and turns down camera, microphone and motion requests.
        webView.uiDelegate = pageUI
        // A long press on a link would load the link's page in a preview, outside the policy.
        webView.allowsLinkPreview = false
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    public override func viewDidLoad() {
        super.viewDidLoad()
        view.addSubview(webView)
        pinToEdges(webView)

        retryButton.setImage(UIImage(systemName: "arrow.clockwise"), for: .normal)
        retryButton.accessibilityLabel = "Retry"
        retryButton.translatesAutoresizingMaskIntoConstraints = false
        retryButton.isHidden = true
        retryButton.addTarget(self, action: #selector(retryTapped), for: .touchUpInside)
        view.addSubview(retryButton)
        NSLayoutConstraint.activate([
            retryButton.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            retryButton.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            retryButton.widthAnchor.constraint(greaterThanOrEqualToConstant: 44),
            retryButton.heightAnchor.constraint(greaterThanOrEqualToConstant: 44),
        ])

        load()
    }

    private func pinToEdges(_ webView: WKWebView) {
        webView.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            webView.topAnchor.constraint(equalTo: view.topAnchor),
            webView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            webView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        ])
    }

    public override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        if isBeingDismissed || isMovingFromParent {
            // A page that is still loading, or never showed, is cut off here.
            if webView.isLoading || isLoadPending { needsLoadWhenShown = true }
            webView.stopLoading()
            if handlerInstalled {
                webView.configuration.userContentController.removeScriptMessageHandler(forName: Self.handlerName)
                handlerInstalled = false
            }
        }
    }

    public override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        if !handlerInstalled {
            webView.configuration.userContentController.add(scriptHandler, name: Self.handlerName)
            handlerInstalled = true
        }
        if needsLoadWhenShown {
            setRetry(visible: false)
            load()
        }
    }

    // MARK: Loading

    private func load() {
        // A sign-out is removing the chat's data: nothing starts until its endSignOut().
        guard AolaChat.signOutsInFlight == 0 else { return }
        needsLoadWhenShown = false
        // An invalid slug loads nothing.
        guard let url = chatURL else { return }
        // The page reads `#id=` only when it boots, and in a web view that holds (or is
        // loading) a document, an address that differs only in its fragment is no new
        // page. So a signed-in address always loads into a fresh web view.
        if url.fragment != nil && webView.url != nil { replaceWebView() }
        isLoadPending = true
        let request = URLRequest(url: url)
        pendingNavigation = performLoad.map { $0(request) } ?? webView.load(request)
    }

    /// Swaps in a fresh, hidden web view with nothing loaded. The old one stops, loses
    /// the bridge's handler and leaves the screen; its callbacks are ignored from now on.
    internal func replaceWebView() {
        let old = webView
        old.stopLoading()
        if handlerInstalled {
            old.configuration.userContentController.removeScriptMessageHandler(forName: Self.handlerName)
        }
        old.removeFromSuperview()
        webView = Self.makeWebView(handler: handlerInstalled ? scriptHandler : nil)
        wire(webView)
        if isViewLoaded {
            view.insertSubview(webView, belowSubview: retryButton)
            pinToEdges(webView)
        }
        webView.isHidden = true
        isLoadPending = false
        pendingNavigation = nil
    }

    /// Shows another chat, or the same chat for another customer, in this controller.
    /// The old page stays hidden from now on: until the new one commits, or for good
    /// if the new slug is invalid, so the visitor never types into the previous chat.
    internal func reload(slug: String, ref: String?, userToken: String?) {
        self.slug = slug
        self.ref = ref
        self.userToken = userToken
        chatURL = ChatAddress.url(slug: slug, ref: ref, userToken: userToken, preferredLanguages: Locale.preferredLanguages)
        // Not on screen yet: viewDidLoad loads the new address.
        guard isViewLoaded else { return }
        setRetry(visible: false)
        // The old page stops, and hides for good if there is nothing new to show:
        // no keyboard left up for it, no retry for a load that cannot start.
        webView.stopLoading()
        webView.endEditing(true)
        webView.isHidden = true
        isLoadPending = false
        pendingNavigation = nil
        load()
    }

    // MARK: Sign-out

    /// Forgets the token and drops the page, so nothing of the customer runs while their
    /// data is removed. Nothing loads until `endSignOut()`.
    internal func beginSignOut() {
        userToken = nil
        chatURL = ChatAddress.url(slug: slug, ref: ref, userToken: nil, preferredLanguages: Locale.preferredLanguages)
        // Not loaded yet: viewDidLoad loads the guest address.
        guard isViewLoaded else { return }
        setRetry(visible: false)
        needsLoadWhenShown = false
        replaceWebView()
    }

    /// Loads the chat once the sign-out is over (a chat that was open, as a guest): now if
    /// it is in a window, otherwise when it is shown again.
    internal func endSignOut() {
        guard isViewLoaded else { return }
        if view.window != nil { load() } else { needsLoadWhenShown = true }
    }

    @objc internal func retryTapped() {
        setRetry(visible: false)
        load()
    }

    private func setRetry(visible: Bool) {
        // An invalid slug has nothing to retry.
        let show = visible && chatURL != nil
        isShowingRetry = show
        retryButton.isHidden = !show
    }

    fileprivate func loadFailed(_ error: Error) {
        let ns = error as NSError
        if ns.domain == NSURLErrorDomain && ns.code == NSURLErrorCancelled { return }
        // Frame-load interruptions come from our own cancelled navigations.
        if ns.domain == "WebKitErrorDomain" && ns.code == 102 { return }
        setRetry(visible: true)
    }

    // MARK: Navigation

    internal func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                          decisionHandler: (WKNavigationActionPolicy) -> Void) {
        // A web view this controller replaced loads nothing and opens nothing.
        guard webView === self.webView else { decisionHandler(.cancel); return }
        let url = navigationAction.request.url
        // Main frame and sub-frames alike: only the chat page may load. Never in a new
        // window: the chat creates none, so such a link opens outside. A link to another
        // business's chat opens outside too; the chat's own redirects (an old slug to
        // the new one), reloads and script navigations stay in place.
        if let slug = LinkPolicy.chatSlug(url), let target = navigationAction.targetFrame,
           !(target.isMainFrame && navigationAction.navigationType == .linkActivated
             && slug != LinkPolicy.chatSlug(webView.url)) {
            decisionHandler(.allow)
            return
        }
        decisionHandler(.cancel)
        // Our own load was sent away from the chat (a redirect to another host or
        // path): WebKit reports only an ignored interruption, and the web view stays blank.
        if isLoadPending, navigationAction.targetFrame?.isMainFrame == true {
            setRetry(visible: true)
        }
        // Only a link (or a new-window link) leaves the app. Script can fake the
        // click, so the gate decides as well.
        if navigationAction.navigationType == .linkActivated || navigationAction.targetFrame == nil,
           let url = url, let outside = LinkPolicy.outsideURL(url),
           actionGate.allowsAction(chatOnScreen: isChatOnScreen) {
            open(outside)
        }
    }

    internal func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        guard webView === self.webView else { return }
        loadFailed(error)
    }

    internal func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        guard webView === self.webView else { return }
        loadFailed(error)
    }

    internal func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        guard webView === self.webView else { return }
        // The page we asked for now fills the web view (the policy lets only chat pages in).
        // Only our own navigation (a server redirect keeps the same object) shows the
        // page: not the old page's, nor one it started itself, nor a commit without one.
        guard isLoadPending, let ours = pendingNavigation, navigation === ours else { return }
        isLoadPending = false
        pendingNavigation = nil
        webView.isHidden = false
    }

    internal func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard webView === self.webView else { return }
        setRetry(visible: false)
    }

    internal func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        guard webView === self.webView else { return }
        // The page is gone and the web view is blank.
        setRetry(visible: true)
    }

    // MARK: Bridge

    /// A message from a page. Only the chat's current web view speaks for it: not one it
    /// replaced, nor a message without one.
    internal func receive(from webView: WKWebView?, body: Any, isMainFrame: Bool,
                          originProtocol: String, originHost: String) {
        guard let webView, webView === self.webView else { return }
        handle(body: body, isMainFrame: isMainFrame, originProtocol: originProtocol, originHost: originHost)
    }

    internal func handle(body: Any, isMainFrame: Bool, originProtocol: String, originHost: String) {
        guard BridgeGate.accepts(isMainFrame: isMainFrame, originProtocol: originProtocol,
                                 originHost: originHost, currentURL: webView.url) else {
            droppedMessages.refused += 1
            return
        }
        guard let card = AolaCard.parse(body) else {
            droppedMessages.unreadable += 1
            return
        }
        // A message carries no tap: the gate decides for the handler and the outside open alike.
        guard actionGate.allowsAction(chatOnScreen: isChatOnScreen) else {
            droppedMessages.gated += 1
            return
        }
        if onCardTap?(card) == true { return }
        if let outside = LinkPolicy.outsideURL(card.url) { open(outside) }
    }

    /// The visitor can see the chat: it is in a window whose scene is in the
    /// foreground and active, its page is not hidden, and nothing is presented over
    /// it. A sheet leaves the chat in the window; `presentedViewController` also
    /// reports a presentation by an ancestor.
    private var isChatOnScreen: Bool {
        guard let window = viewIfLoaded?.window, !webView.isHidden,
              presentedViewController == nil else { return false }
        return actionGate.isSceneActive(window.windowScene)
    }

    private func open(_ url: URL) { openOutside(url) }
}

/// Receives WebKit callbacks without making the view controller an Objective-C
/// delegate with public visibility, and keeps its own reference to it weak.
@available(iOSApplicationExtension, unavailable)
private final class BridgeReceiver: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
    weak var owner: AolaChatViewController?

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void) {
        guard let owner = owner else { decisionHandler(.cancel); return }
        owner.webView(webView, decidePolicyFor: navigationAction, decisionHandler: decisionHandler)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        owner?.webView(webView, didFailProvisionalNavigation: navigation, withError: error)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        owner?.webView(webView, didFail: navigation, withError: error)
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        owner?.webView(webView, didCommit: navigation)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        owner?.webView(webView, didFinish: navigation)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        owner?.webViewWebContentProcessDidTerminate(webView)
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let owner = owner else { return }
        let frame = message.frameInfo
        let origin = frame.securityOrigin
        // The controller checks that the message comes from its current web view.
        owner.receive(from: message.webView, body: message.body, isMainFrame: frame.isMainFrame,
                      originProtocol: origin.protocol, originHost: origin.host)
    }
}

/// Answers what the page asks of the app: no new web view, ever, and no camera,
/// microphone or motion sensors. (WebKit has no public hook for location; the chat never asks.)
private final class PageUIDelegate: NSObject, WKUIDelegate {
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        nil
    }

    func webView(_ webView: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin,
                 initiatedByFrame frame: WKFrameInfo, type: WKMediaCaptureType,
                 decisionHandler: @escaping @MainActor @Sendable (WKPermissionDecision) -> Void) {
        decisionHandler(.deny)
    }

    /// Motion and orientation sensors: the chat has no use for them.
    func webView(_ webView: WKWebView, requestDeviceOrientationAndMotionPermissionFor origin: WKSecurityOrigin,
                 initiatedByFrame frame: WKFrameInfo,
                 decisionHandler: @escaping @MainActor @Sendable (WKPermissionDecision) -> Void) {
        decisionHandler(.deny)
    }
}
