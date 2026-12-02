import XCTest
import WebKit
@testable import AolaChat

// WebKit's own dealloc of these objects traps when they are built by hand,
// so the fakes are kept alive for the whole test run.
@MainActor private var keepAlive: [AnyObject] = []

private final class FakeFrame: WKFrameInfo {
    private let main: Bool
    init(isMain: Bool) { main = isMain; super.init(); MainActor.assumeIsolated { keepAlive.append(self) } }
    override var isMainFrame: Bool { main }
}

private final class FakeAction: WKNavigationAction {
    private let req: URLRequest
    private let type: WKNavigationType
    private let target: WKFrameInfo?
    init(url: String, type: WKNavigationType, target: WKFrameInfo?) {
        req = URLRequest(url: URL(string: url)!)
        self.type = type
        self.target = target
        super.init()
        MainActor.assumeIsolated { keepAlive.append(self) }
    }
    override var request: URLRequest { req }
    override var navigationType: WKNavigationType { type }
    override var targetFrame: WKFrameInfo? { target }
}

private let chatURL = "https://chat.aola.ai/c/test-shop?app=1&ref=ios"
private let tokenA = "aaaa.bbbb.cccc"

private final class Clock { var now: TimeInterval = 1000 }

@MainActor
final class ChatViewControllerTests: XCTestCase {
    private let clock = Clock()
    /// The navigation the chat's last load returned.
    private var lastLoad: WKNavigation?

    /// A chat on screen in an active scene, showing an offline page on the chat
    /// origin (real WebKit, no network), with a test clock. With `offline: false`
    /// its load never reaches WebKit and stays pending; its navigation (`lastLoad`)
    /// is a real one from another web view, for the test to commit.
    /// `page` is the address the offline page shows, as after a server redirect.
    private func make(slug: String = "test-shop", userToken: String? = nil, page: String = chatURL,
                      inWindow: Bool = true, offline: Bool = true) async throws -> (AolaChatViewController, () -> [URL]) {
        let vc = AolaChatViewController(slug: slug, userToken: userToken)
        var opened: [URL] = []
        vc.openOutside = { opened.append($0) }
        vc.performLoad = { [unowned self, unowned vc] _ in
            let navigation = offline
                ? vc.webView.loadHTMLString("<html><body>hi</body></html>", baseURL: URL(string: page))
                : foreignNavigation()
            lastLoad = navigation
            return navigation
        }
        let clock = clock
        vc.actionGate.now = { clock.now }
        vc.actionGate.isSceneActive = { $0 != nil }
        vc.loadViewIfNeeded()
        if inWindow {
            let window = UIWindow(frame: UIScreen.main.bounds)
            window.rootViewController = vc
            window.makeKeyAndVisible()
            addTeardownBlock { window.isHidden = true }
        }
        if offline { try await waitForPage(vc, at: page) }
        return (vc, { opened })
    }

    private func waitForPage(_ vc: AolaChatViewController, at page: String = chatURL) async throws {
        try await waitForChatPage(vc.webView, at: XCTUnwrap(URL(string: page)))
    }

    /// A real navigation object that is not ours, from another web view.
    private func foreignNavigation() -> WKNavigation {
        let other = WKWebView(frame: .zero)
        keepAlive.append(other)
        return other.loadHTMLString("<p>x</p>", baseURL: nil)!
    }

    private func decide(_ vc: AolaChatViewController, _ a: WKNavigationAction) -> WKNavigationActionPolicy {
        var result: WKNavigationActionPolicy?
        vc.webView(vc.webView, decidePolicyFor: a) { result = $0 }
        return result ?? .cancel
    }

    func testWebViewIsLockedDown() async throws {
        let (vc, _) = try await make()
        let wv = vc.webView
        XCTAssertFalse(wv.configuration.preferences.javaScriptCanOpenWindowsAutomatically)
        XCTAssertTrue(wv.configuration.websiteDataStore === WKWebsiteDataStore.default())
        let delegate = try XCTUnwrap(wv.uiDelegate, "no uiDelegate")
        let selector = #selector(WKUIDelegate.webView(_:createWebViewWith:for:windowFeatures:))
        XCTAssertTrue(delegate.responds(to: selector), "the delegate must answer new-window requests itself")
        let created = delegate.webView?(wv, createWebViewWith: WKWebViewConfiguration(),
                                        for: FakeAction(url: "https://evil.com", type: .other, target: nil),
                                        windowFeatures: WKWindowFeatures())
        XCTAssertNil(created)
    }

    func testNoPopUpsAndNoLinkPreviews() async throws {
        let (vc, _) = try await make()
        let wv = vc.webView
        let delegate = try XCTUnwrap(wv.uiDelegate)
        XCTAssertNil(delegate.webView?(wv, createWebViewWith: WKWebViewConfiguration(),
                                             for: FakeAction(url: "https://chat.aola.ai/c/test-shop", type: .linkActivated, target: nil),
                                             windowFeatures: WKWindowFeatures()))
        XCTAssertFalse(wv.allowsLinkPreview)
    }

    func testRetryShownWhenThePageProcessEnds() async throws {
        let (vc, _) = try await make(offline: false)
        let ours = try XCTUnwrap(lastLoad)
        var loads = 0
        vc.performLoad = { _ in loads += 1; return nil }
        vc.webView(vc.webView, didCommit: ours)
        vc.webView(vc.webView, didFinish: ours)
        XCTAssertFalse(vc.isShowingRetry)
        vc.webView.navigationDelegate?.webViewWebContentProcessDidTerminate?(vc.webView)
        XCTAssertTrue(vc.isShowingRetry)
        vc.retryTapped()
        XCTAssertEqual(loads, 1)
        XCTAssertFalse(vc.isShowingRetry)
    }

    /// The chat page's own load is redirected to another host: the policy cancels
    /// it and WebKit reports only a frame-load interruption, which is ignored.
    func testRetryShownWhenTheLoadIsRedirectedAway() async throws {
        let (vc, _) = try await make(offline: false) // its load has started
        XCTAssertEqual(decide(vc, FakeAction(url: "https://evil.com/landing", type: .other, target: FakeFrame(isMain: true))), .cancel)
        vc.webView(vc.webView, didFailProvisionalNavigation: nil, withError: NSError(domain: "WebKitErrorDomain", code: 102))
        XCTAssertTrue(vc.isShowingRetry)
    }

    func testNoRetryForCancelledNavigationsWhileThePageShows() async throws {
        let (vc, _) = try await make(offline: false)
        // Before the page commits, a sub-frame cancel leaves the page alone.
        XCTAssertEqual(decide(vc, FakeAction(url: "https://evil.com/ad", type: .other, target: FakeFrame(isMain: false))), .cancel)
        XCTAssertFalse(vc.isShowingRetry)
        vc.webView(vc.webView, didCommit: try XCTUnwrap(lastLoad))
        // The page shows: a link or a script navigation it starts is cancelled, the page stays.
        XCTAssertEqual(decide(vc, FakeAction(url: "https://evil.com/x", type: .linkActivated, target: FakeFrame(isMain: true))), .cancel)
        XCTAssertEqual(decide(vc, FakeAction(url: "https://evil.com/y", type: .other, target: FakeFrame(isMain: true))), .cancel)
        XCTAssertFalse(vc.isShowingRetry)
    }

    func testNavigationPolicy() async throws {
        let (vc, opened) = try await make()
        let main = FakeFrame(isMain: true)
        XCTAssertEqual(decide(vc, FakeAction(url: chatURL, type: .other, target: main)), .allow)

        XCTAssertEqual(decide(vc, FakeAction(url: "https://evil.com/x", type: .linkActivated, target: main)), .cancel)
        XCTAssertEqual(opened(), [URL(string: "https://evil.com/x")!])

        XCTAssertEqual(decide(vc, FakeAction(url: "javascript:alert(1)", type: .linkActivated, target: main)), .cancel)
        XCTAssertEqual(opened().count, 1)

        // target="_blank" card link (no target frame)
        clock.now += 1
        XCTAssertEqual(decide(vc, FakeAction(url: "https://example.com/e/1", type: .other, target: nil)), .cancel)
        XCTAssertEqual(opened().count, 2)

        // Sub-frame, not user-activated: cancelled silently.
        let sub = FakeFrame(isMain: false)
        XCTAssertEqual(decide(vc, FakeAction(url: "https://evil.com", type: .other, target: sub)), .cancel)
        XCTAssertEqual(opened().count, 2)
        // Main frame, not user-activated, other host: cancelled silently.
        XCTAssertEqual(decide(vc, FakeAction(url: "https://evil.com", type: .other, target: main)), .cancel)
        XCTAssertEqual(opened().count, 2)
        // Sub-frame on the chat host is allowed.
        XCTAssertEqual(decide(vc, FakeAction(url: chatURL, type: .other, target: sub)), .allow)
        // Look-alike host.
        XCTAssertEqual(decide(vc, FakeAction(url: "https://chat.aola.ai.evil.com/", type: .other, target: main)), .cancel)
    }

    /// Only chat pages load, in any frame: another business's chat may (an old slug
    /// redirects to the new one), other paths on the chat host may not.
    func testOnlyChatPathsLoad() async throws {
        let (vc, opened) = try await make()
        let main = FakeFrame(isMain: true), sub = FakeFrame(isMain: false)
        XCTAssertEqual(decide(vc, FakeAction(url: "https://chat.aola.ai/c/other-shop?app=1", type: .other, target: main)), .allow)
        for u in ["https://chat.aola.ai/", "https://chat.aola.ai/w/v1/x", "https://chat.aola.ai/c/", "https://chat.aola.ai/c/a/b", "https://chat.aola.ai/c/Bad"] {
            XCTAssertEqual(decide(vc, FakeAction(url: u, type: .other, target: main)), .cancel, u)
            XCTAssertEqual(decide(vc, FakeAction(url: u, type: .other, target: sub)), .cancel, u)
        }
        XCTAssertTrue(opened().isEmpty)
        // A link to another path on the chat host opens outside, like any link.
        XCTAssertEqual(decide(vc, FakeAction(url: "https://chat.aola.ai/w/v1/x", type: .linkActivated, target: main)), .cancel)
        XCTAssertEqual(opened(), [URL(string: "https://chat.aola.ai/w/v1/x")!])
    }

    /// Every link in the chat opens a new window (`target=_blank`), and the chat never
    /// creates one: a new-window navigation never loads, even to a chat page. It opens
    /// outside, through the gate.
    func testNewWindowNavigationsOpenOutsideEvenToAChatPage() async throws {
        let (vc, opened) = try await make()
        let other = "https://chat.aola.ai/c/other-shop?app=1"
        XCTAssertEqual(decide(vc, FakeAction(url: other, type: .linkActivated, target: nil)), .cancel)
        XCTAssertEqual(opened(), [URL(string: other)!])
        clock.now += 1
        XCTAssertEqual(decide(vc, FakeAction(url: chatURL, type: .linkActivated, target: nil)), .cancel)
        XCTAssertEqual(opened(), [URL(string: other)!, URL(string: chatURL)!])
        // Through the gate: within the second, or with the chat off screen, nothing opens.
        XCTAssertEqual(decide(vc, FakeAction(url: other, type: .linkActivated, target: nil)), .cancel)
        clock.now += 1
        vc.actionGate.isSceneActive = { _ in false }
        XCTAssertEqual(decide(vc, FakeAction(url: other, type: .linkActivated, target: nil)), .cancel)
        XCTAssertEqual(opened().count, 2)
    }

    /// A link to another business's chat opens outside, in the browser, through the
    /// gate. The chat's own page, its reloads and redirects (an old slug to the new
    /// one) still load in place.
    func testLinkToAnotherChatOpensOutside() async throws {
        let (vc, opened) = try await make()
        let main = FakeFrame(isMain: true)
        let other = "https://chat.aola.ai/c/other-shop?app=1"
        XCTAssertEqual(decide(vc, FakeAction(url: other, type: .linkActivated, target: main)), .cancel)
        XCTAssertEqual(opened(), [URL(string: other)!])
        clock.now += 1
        XCTAssertEqual(decide(vc, FakeAction(url: "https://chat.aola.ai/c/test-shop?lang=en", type: .linkActivated, target: main)), .allow)
        XCTAssertEqual(decide(vc, FakeAction(url: chatURL, type: .reload, target: main)), .allow)
        XCTAssertEqual(decide(vc, FakeAction(url: other, type: .other, target: main)), .allow)
        XCTAssertEqual(opened().count, 1)
        vc.actionGate.isSceneActive = { _ in false }
        XCTAssertEqual(decide(vc, FakeAction(url: "https://chat.aola.ai/c/third-shop", type: .linkActivated, target: main)), .cancel)
        XCTAssertEqual(opened().count, 1)
    }

    /// After the app's slug redirected to a new one, the page shown is the chat: a link
    /// to it stays in place, a link to another chat opens outside.
    func testLinksCompareWithThePageShown() async throws {
        let (vc, opened) = try await make(slug: "old-shop", page: "https://chat.aola.ai/c/new-shop?app=1&ref=ios")
        let main = FakeFrame(isMain: true)
        XCTAssertEqual(decide(vc, FakeAction(url: "https://chat.aola.ai/c/new-shop", type: .linkActivated, target: main)), .allow)
        XCTAssertTrue(opened().isEmpty)
        XCTAssertEqual(decide(vc, FakeAction(url: "https://chat.aola.ai/c/other-shop", type: .linkActivated, target: main)), .cancel)
        XCTAssertEqual(opened(), [URL(string: "https://chat.aola.ai/c/other-shop")!])
    }

    func testInvalidSlugLoadsNothing() {
        let vc = AolaChatViewController(slug: "Bad!")
        vc.loadViewIfNeeded()
        XCTAssertNil(vc.webView.url)
    }

    func testHandlerCalledOnce() async throws {
        let (vc, opened) = try await make()
        var calls = 0
        vc.onCardTap = { card in
            XCTAssertEqual(card.itemId, "a1")
            calls += 1
            return true
        }
        vc.handle(body: body, isMainFrame: true, originProtocol: "https", originHost: "chat.aola.ai")
        XCTAssertEqual(calls, 1)
        XCTAssertTrue(opened().isEmpty)
    }

    /// The handler's type says it runs on the main actor, for the controller and the
    /// SwiftUI view alike.
    func testCardHandlerTypeIsMainActor() {
        let handler: @MainActor (AolaCard) -> Bool = { _ in true }
        let vc = AolaChatViewController(slug: "Bad!")
        vc.onCardTap = handler
        _ = AolaChatView(slug: "Bad!", onCardTap: handler)
        XCTAssertTrue(type(of: vc.onCardTap) == (@MainActor (AolaCard) -> Bool)?.self, "\(type(of: vc.onCardTap))")
    }

    func testFalseOpensOutside() async throws {
        let (vc, opened) = try await make()
        vc.onCardTap = { _ in false }
        vc.handle(body: body, isMainFrame: true, originProtocol: "https", originHost: "chat.aola.ai")
        XCTAssertEqual(opened(), [URL(string: "https://example.com/e/1")!])

        let (vc2, opened2) = try await make()
        vc2.handle(body: body, isMainFrame: true, originProtocol: "https", originHost: "chat.aola.ai")
        XCTAssertEqual(opened2(), [URL(string: "https://example.com/e/1")!])
    }

    func testBridgeIgnoresWrongFrameOriginOrPage() async throws {
        let (vc, opened) = try await make()
        var calls = 0
        vc.onCardTap = { _ in calls += 1; return false }
        vc.handle(body: body, isMainFrame: false, originProtocol: "https", originHost: "chat.aola.ai")
        vc.handle(body: body, isMainFrame: true, originProtocol: "https", originHost: "evil.com")
        vc.handle(body: body, isMainFrame: true, originProtocol: "http", originHost: "chat.aola.ai")
        vc.handle(body: ["type": "x"], isMainFrame: true, originProtocol: "https", originHost: "chat.aola.ai")
        XCTAssertEqual(calls, 0)
        XCTAssertTrue(opened().isEmpty)
    }

    /// The chat's scene is in the background, or inactive (Control Center, a call,
    /// another app's window over it), even if another scene of the app is active.
    func testNothingHappensWhileTheSceneIsInactive() async throws {
        let (vc, opened) = try await make()
        vc.actionGate.isSceneActive = { _ in false }
        var calls = 0
        vc.onCardTap = { _ in calls += 1; return false }
        vc.handle(body: body, isMainFrame: true, originProtocol: "https", originHost: "chat.aola.ai")
        XCTAssertEqual(decide(vc, FakeAction(url: "https://example.com/x", type: .linkActivated, target: FakeFrame(isMain: true))), .cancel)
        XCTAssertEqual(calls, 0)
        XCTAssertTrue(opened().isEmpty)
    }

    /// Something presented over the chat itself (an alert, a sheet): the chat stays in
    /// the window. (UIKit never finishes the transition in this test runner, so the
    /// presentation can't be dismissed here.)
    func testNothingHappensWhileSomethingIsPresentedOver() async throws {
        let (vc, opened) = try await make()
        var calls = 0
        vc.onCardTap = { _ in calls += 1; return false }
        vc.present(UIViewController(), animated: false)
        XCTAssertNotNil(vc.presentedViewController)
        XCTAssertNotNil(vc.viewIfLoaded?.window)
        vc.handle(body: body, isMainFrame: true, originProtocol: "https", originHost: "chat.aola.ai")
        XCTAssertEqual(decide(vc, FakeAction(url: "https://example.com/x", type: .linkActivated, target: FakeFrame(isMain: true))), .cancel)
        XCTAssertEqual(calls, 0)
        XCTAssertTrue(opened().isEmpty)
    }

    func testNothingHappensOutsideAWindow() async throws {
        let (vc, opened) = try await make(inWindow: false)
        vc.loadViewIfNeeded()
        var calls = 0
        vc.onCardTap = { _ in calls += 1; return false }
        vc.handle(body: body, isMainFrame: true, originProtocol: "https", originHost: "chat.aola.ai")
        XCTAssertEqual(decide(vc, FakeAction(url: "https://example.com/x", type: .linkActivated, target: FakeFrame(isMain: true))), .cancel)
        XCTAssertEqual(calls, 0)
        XCTAssertTrue(opened().isEmpty)
    }

    /// Card taps and outside links share one limit: one action per second.
    func testOneActionPerSecondAcrossCardsAndLinks() async throws {
        let (vc, opened) = try await make()
        var calls = 0
        vc.onCardTap = { _ in calls += 1; return true }
        let link = { FakeAction(url: "https://example.com/x", type: .linkActivated, target: FakeFrame(isMain: true)) }
        vc.handle(body: body, isMainFrame: true, originProtocol: "https", originHost: "chat.aola.ai")
        XCTAssertEqual(calls, 1)
        clock.now += 0.5
        XCTAssertEqual(decide(vc, link()), .cancel)
        vc.handle(body: body, isMainFrame: true, originProtocol: "https", originHost: "chat.aola.ai")
        XCTAssertEqual(calls, 1)
        XCTAssertTrue(opened().isEmpty)
        clock.now += 0.5
        XCTAssertEqual(decide(vc, link()), .cancel)
        XCTAssertEqual(opened().count, 1)
        vc.handle(body: body, isMainFrame: true, originProtocol: "https", originHost: "chat.aola.ai")
        XCTAssertEqual(calls, 1)
    }

    func testReloadLoadsNewAddressAndHidesOldPageUntilItCommits() async throws {
        let (vc, _) = try await make()
        var requests: [URL] = []
        var ours: WKNavigation?
        vc.performLoad = { [self] in requests.append($0.url!); ours = foreignNavigation(); return ours }
        var calls = 0
        vc.onCardTap = { _ in calls += 1; return true }
        vc.webView(vc.webView, didFailProvisionalNavigation: nil, withError: NSError(domain: NSURLErrorDomain, code: NSURLErrorNotConnectedToInternet))
        XCTAssertTrue(vc.isShowingRetry)

        vc.reload(slug: "b-shop", ref: "help", userToken: nil)
        XCTAssertFalse(vc.isShowingRetry)
        XCTAssertEqual(requests.count, 1)
        let url = try XCTUnwrap(requests.last)
        XCTAssertEqual(url.path, "/c/b-shop")
        XCTAssertTrue(url.query?.contains("ref=help") == true, url.absoluteString)
        // Until the new page commits, the old one is hidden and can't act.
        XCTAssertTrue(vc.webView.isHidden)
        vc.handle(body: body, isMainFrame: true, originProtocol: "https", originHost: "chat.aola.ai")
        XCTAssertEqual(calls, 0)
        // Another navigation committing (the old page's own, say) does not unhide it.
        vc.webView(vc.webView, didCommit: foreignNavigation())
        XCTAssertTrue(vc.webView.isHidden)
        vc.handle(body: body, isMainFrame: true, originProtocol: "https", originHost: "chat.aola.ai")
        XCTAssertEqual(calls, 0)
        vc.webView(vc.webView, didCommit: ours)
        XCTAssertFalse(vc.webView.isHidden)
        vc.handle(body: body, isMainFrame: true, originProtocol: "https", originHost: "chat.aola.ai")
        XCTAssertEqual(calls, 1)
    }

    /// A commit reported without a navigation object is never taken for ours, even
    /// when our load returned none.
    func testCommitWithoutANavigationDoesNotShowThePage() async throws {
        let (vc, _) = try await make()
        vc.performLoad = { _ in nil }
        vc.reload(slug: "b-shop", ref: nil, userToken: nil)
        XCTAssertTrue(vc.webView.isHidden)
        vc.webView(vc.webView, didCommit: nil)
        XCTAssertTrue(vc.webView.isHidden, "a commit without a navigation showed the page")
    }

    func testReloadBeforeTheViewLoadsLoadsOnce() {
        let vc = AolaChatViewController(slug: "a-shop")
        var requests: [URL] = []
        vc.performLoad = { requests.append($0.url!); return nil } // no network
        vc.reload(slug: "b-shop", ref: nil, userToken: nil)
        XCTAssertTrue(requests.isEmpty)
        vc.loadViewIfNeeded()
        XCTAssertEqual(requests.map(\.path), ["/c/b-shop"])
        XCTAssertFalse(vc.webView.isHidden)
    }

    func testReloadToInvalidSlugStopsAndShowsNothing() async throws {
        let (vc, opened) = try await make()
        var loads = 0
        vc.performLoad = { _ in loads += 1; return nil }
        var calls = 0
        vc.onCardTap = { _ in calls += 1; return false }
        vc.reload(slug: "Bad!", ref: nil, userToken: nil)
        XCTAssertEqual(loads, 0)
        XCTAssertTrue(vc.webView.isHidden)
        XCTAssertFalse(vc.isShowingRetry)
        // A retry that cannot load must not show, whatever the web view reports.
        vc.webView.navigationDelegate?.webViewWebContentProcessDidTerminate?(vc.webView)
        XCTAssertFalse(vc.isShowingRetry, "no retry after the process ended")
        vc.webView(vc.webView, didFailProvisionalNavigation: nil, withError: NSError(domain: NSURLErrorDomain, code: NSURLErrorNotConnectedToInternet))
        XCTAssertFalse(vc.isShowingRetry, "no retry after a failure")
        vc.retryTapped()
        XCTAssertEqual(loads, 0)
        // The old page may still run: it stays hidden, even if it loads a chat page itself,
        // and can make the app do nothing.
        vc.webView(vc.webView, didCommit: foreignNavigation())
        XCTAssertTrue(vc.webView.isHidden)
        vc.handle(body: body, isMainFrame: true, originProtocol: "https", originHost: "chat.aola.ai")
        XCTAssertEqual(decide(vc, FakeAction(url: "https://example.com/x", type: .linkActivated, target: FakeFrame(isMain: true))), .cancel)
        XCTAssertEqual(calls, 0)
        XCTAssertTrue(opened().isEmpty)
    }

    /// The old page is stopped and its keyboard dismissed, so nothing typed goes to it.
    func testReloadToInvalidSlugStopsPageAndDismissesKeyboard() async throws {
        let (vc, _) = try await make()
        let field = UITextField(frame: CGRect(x: 0, y: 0, width: 100, height: 40))
        vc.webView.addSubview(field)
        XCTAssertTrue(field.becomeFirstResponder(), "test setup: the field takes focus")
        vc.reload(slug: "Bad!", ref: nil, userToken: nil)
        XCTAssertFalse(field.isFirstResponder, "the keyboard stays up for the old page")
        XCTAssertTrue(vc.webView.isHidden)
        XCTAssertFalse(vc.webView.isLoading)
    }

    // MARK: Signed in

    func testTokenGoesInTheFirstLoad() {
        let vc = AolaChatViewController(slug: "test-shop", userToken: tokenA)
        var requests: [URL] = []
        vc.performLoad = { requests.append($0.url!); return nil }
        vc.loadViewIfNeeded()
        XCTAssertEqual(requests.map(\.fragment), ["id=aaaa.bbbb.cccc"])
        XCTAssertEqual(vc.userToken, tokenA)
    }

    func testTokenChangeLoadsIntoAFreshHiddenWebView() async throws {
        let (vc, _) = try await make()                       // guest page showing
        let old = vc.webView
        var requests: [URL] = []; var ours: WKNavigation?
        vc.performLoad = { [self] in requests.append($0.url!); ours = foreignNavigation(); return ours }
        vc.reload(slug: "test-shop", ref: nil, userToken: tokenA)
        XCTAssertFalse(vc.webView === old); XCTAssertNil(old.superview); XCTAssertTrue(vc.webView.superview === vc.view)
        XCTAssertEqual(requests.map(\.fragment), ["id=aaaa.bbbb.cccc"])
        XCTAssertTrue(vc.webView.isHidden)
        vc.webView(vc.webView, didCommit: try XCTUnwrap(ours))
        XCTAssertFalse(vc.webView.isHidden)
    }

    func testFreshWebViewIsLockedDownAndBridged() async throws {
        let (vc, _) = try await make()                       // make's performLoad loads offline HTML into vc.webView
        let old = vc.webView
        vc.reload(slug: "test-shop", ref: nil, userToken: tokenA)
        try await waitForPage(vc)
        let wv = vc.webView
        XCTAssertFalse(wv === old)
        XCTAssertTrue(wv.configuration.websiteDataStore === WKWebsiteDataStore.default())
        XCTAssertFalse(wv.configuration.preferences.javaScriptCanOpenWindowsAutomatically)
        XCTAssertFalse(wv.allowsLinkPreview)
        // The same delegates as the first web view: the navigation policy and the page's requests.
        let ui = try XCTUnwrap(wv.uiDelegate, "the fresh web view has no uiDelegate")
        let oldUI = try XCTUnwrap(old.uiDelegate)
        XCTAssertTrue(ui === oldUI, "the fresh web view has another uiDelegate")
        let navigation = try XCTUnwrap(wv.navigationDelegate, "the fresh web view has no navigationDelegate")
        let oldNavigation = try XCTUnwrap(old.navigationDelegate)
        XCTAssertTrue(navigation === oldNavigation, "the fresh web view has another navigationDelegate")
        XCTAssertNil(ui.webView?(wv, createWebViewWith: WKWebViewConfiguration(),
            for: FakeAction(url: "https://evil.com", type: .other, target: nil), windowFeatures: WKWindowFeatures()))
        // Its real commit went through the bridge.
        XCTAssertFalse(wv.isHidden)
        let handler = await evaluate(wv, "typeof window.webkit.messageHandlers.aola")
        XCTAssertEqual(handler, "object")
    }

    func testRetryOfASignedInChatUsesAFreshWebView() async throws {
        let (vc, _) = try await make(userToken: tokenA)
        let first = vc.webView
        vc.webView(vc.webView, didFailProvisionalNavigation: nil, withError: NSError(domain: NSURLErrorDomain, code: NSURLErrorNotConnectedToInternet))
        vc.retryTapped()
        XCTAssertFalse(vc.webView === first)
    }

    func testGuestRetryKeepsItsWebView() async throws {          // 1.0.0 behaviour
        let (vc, _) = try await make()
        let first = vc.webView
        vc.webView(vc.webView, didFailProvisionalNavigation: nil, withError: NSError(domain: NSURLErrorDomain, code: NSURLErrorNotConnectedToInternet))
        vc.retryTapped()
        XCTAssertTrue(vc.webView === first)
    }

    func testAReplacedWebViewCanDoNothing() async throws {
        let (vc, opened) = try await make()
        var calls = 0; vc.onCardTap = { _ in calls += 1; return true }
        let old = vc.webView
        vc.performLoad = { _ in nil }
        vc.reload(slug: "test-shop", ref: nil, userToken: tokenA)
        // The controller's own methods, as `decide` calls them (the delegate's handler is @Sendable and can't set a local).
        var policy: WKNavigationActionPolicy?
        vc.webView(old, decidePolicyFor: FakeAction(url: "https://chat.aola.ai/c/test-shop", type: .other, target: FakeFrame(isMain: true))) { policy = $0 }
        XCTAssertEqual(policy, .cancel)
        vc.webView(old, decidePolicyFor: FakeAction(url: "https://example.com/x", type: .linkActivated, target: FakeFrame(isMain: true))) { _ in }
        old.navigationDelegate?.webViewWebContentProcessDidTerminate?(old)
        let handler = await evaluate(old, "typeof (window.webkit && window.webkit.messageHandlers.aola)")
        XCTAssertEqual(handler, "undefined")
        XCTAssertTrue(opened().isEmpty); XCTAssertEqual(calls, 0); XCTAssertFalse(vc.isShowingRetry)
    }

    /// Each load callback from a replaced web view is ignored on its own: a stale failure,
    /// commit or finish never changes what the current chat shows.
    func testAReplacedWebViewsLoadCallbacksAreIgnored() async throws {
        let (vc, _) = try await make()
        let old = vc.webView
        var ours: WKNavigation?
        vc.performLoad = { [self] _ in ours = foreignNavigation(); return ours }
        vc.reload(slug: "test-shop", ref: nil, userToken: tokenA)
        let navigation = try XCTUnwrap(ours)
        XCTAssertFalse(vc.webView === old)
        XCTAssertTrue(vc.webView.isHidden)
        let offline = NSError(domain: NSURLErrorDomain, code: NSURLErrorNotConnectedToInternet)
        vc.webView(old, didFailProvisionalNavigation: nil, withError: offline)
        XCTAssertFalse(vc.isShowingRetry, "the replaced web view's provisional failure showed a retry")
        vc.webView(old, didFail: nil, withError: offline)
        XCTAssertFalse(vc.isShowingRetry, "the replaced web view's failure showed a retry")
        // Its commit, even with the new load's navigation, shows nothing, and the new
        // load's own commit still shows the new page.
        vc.webView(old, didCommit: navigation)
        XCTAssertTrue(vc.webView.isHidden)
        XCTAssertTrue(old.isHidden, "the replaced web view's commit showed it")
        vc.webView(vc.webView, didCommit: navigation)
        XCTAssertFalse(vc.webView.isHidden, "the replaced web view's commit took the new page's")
        // The current chat fails and shows its retry: the replaced web view finishing does not hide it.
        vc.webView(vc.webView, didFail: nil, withError: offline)
        XCTAssertTrue(vc.isShowingRetry)
        vc.webView(old, didFinish: nil)
        XCTAssertTrue(vc.isShowingRetry, "the replaced web view's finish hid the current chat's retry")
    }

    /// A message already on its way from a replaced web view is ignored: only the page in
    /// the current web view speaks for the chat.
    func testAMessageFromAReplacedWebViewIsIgnored() async throws {
        let (vc, opened) = try await make()
        var calls = 0; vc.onCardTap = { _ in calls += 1; return false }
        let old = vc.webView
        vc.reload(slug: "test-shop", ref: nil, userToken: tokenA)
        try await waitForPage(vc)                            // the new page is on screen
        XCTAssertFalse(vc.webView === old)
        XCTAssertFalse(vc.webView.isHidden)
        let dropped = vc.droppedMessages
        vc.receive(from: old, body: body, isMainFrame: true, originProtocol: "https", originHost: "chat.aola.ai")
        vc.receive(from: nil, body: body, isMainFrame: true, originProtocol: "https", originHost: "chat.aola.ai")
        XCTAssertEqual(calls, 0, "a message from the replaced web view reached the card handler")
        XCTAssertTrue(opened().isEmpty, "a message from the replaced web view opened a link")
        XCTAssertEqual(vc.droppedMessages.refused, dropped.refused)
        XCTAssertEqual(vc.droppedMessages.unreadable, dropped.unreadable)
        XCTAssertEqual(vc.droppedMessages.gated, dropped.gated)
        // The same message from the current web view acts.
        vc.receive(from: vc.webView, body: body, isMainFrame: true, originProtocol: "https", originHost: "chat.aola.ai")
        XCTAssertEqual(calls, 1)
        XCTAssertEqual(opened(), [URL(string: "https://example.com/e/1")!])
    }

    func testReplacedWebViewIsReleased() async throws {
        let (vc, _) = try await make()
        // Assigned, not initialized: Swift 6.2+ warns on a `weak var` never mutated, and CI's Xcode 16 has no `weak let`.
        weak var old: WKWebView?
        old = vc.webView
        vc.performLoad = { _ in nil }
        vc.reload(slug: "test-shop", ref: nil, userToken: tokenA)
        let deadline = Date().addingTimeInterval(3)
        while old != nil && Date() < deadline { try await Task.sleep(nanoseconds: 20_000_000) }
        XCTAssertNil(old)
    }

    func testInvalidInitialSlugShowsNoRetryEvenIfTheProcessEnds() async throws {
        let vc = AolaChatViewController(slug: "Bad!")
        vc.loadViewIfNeeded()
        vc.webView.navigationDelegate?.webViewWebContentProcessDidTerminate?(vc.webView)
        XCTAssertFalse(vc.isShowingRetry)
    }

    private final class Weak { weak var vc: AolaChatViewController? }

    private func embedChat(in host: UIViewController, into box: Weak) {
        let vc = AolaChatViewController(slug: "Bad!") // loads nothing itself: no network
        vc.onCardTap = { _ in true }
        box.vc = vc
        host.addChild(vc)
        host.view.addSubview(vc.view)
        vc.didMove(toParent: host)
        // A page load in flight: the chat is dismissed while loading.
        vc.webView.loadHTMLString("<html><body>hi</body></html>", baseURL: URL(string: chatURL))
        XCTAssertTrue(vc.webView.isLoading)
    }

    private func removeChat(from host: UIViewController, _ box: Weak) {
        guard let vc = box.vc else { return }
        vc.willMove(toParent: nil)
        vc.view.removeFromSuperview()
        vc.removeFromParent()
    }

    /// Uses child containment: in a unit-test window UIKit keeps even a plain
    /// presented-then-dismissed controller alive, so presentation proves nothing.
    func testDeallocatesAfterDismiss() async throws {
        let box = Weak()
        let host = UIViewController()
        let window = UIWindow(frame: UIScreen.main.bounds)
        window.rootViewController = host
        window.makeKeyAndVisible()
        embedChat(in: host, into: box)
        XCTAssertNotNil(box.vc)
        removeChat(from: host, box)
        for _ in 0..<60 where box.vc != nil { try await Task.sleep(nanoseconds: 50_000_000) }
        XCTAssertNil(box.vc)
    }

    // MARK: Shown again (a kept controller, pushed again after a pop)

    private func show(_ vc: AolaChatViewController, in host: UIViewController) {
        host.addChild(vc)
        host.view.addSubview(vc.view)
        vc.view.frame = host.view.bounds
        vc.didMove(toParent: host)
    }

    private func leave(_ vc: AolaChatViewController) {
        vc.willMove(toParent: nil)
        vc.view.removeFromSuperview()
        vc.removeFromParent()
    }

    private func bodyText(_ vc: AolaChatViewController) async -> String {
        await withCheckedContinuation { c in
            vc.webView.evaluateJavaScript("document.body ? document.body.innerText : ''") { r, _ in
                c.resume(returning: r as? String ?? "")
            }
        }
    }

    /// A chat kept by the app, with an offline page and a load counter.
    private func keptChat() -> (AolaChatViewController, UIViewController, () -> Int) {
        let host = UIViewController()
        let window = UIWindow(frame: UIScreen.main.bounds)
        window.rootViewController = host
        window.makeKeyAndVisible()
        addTeardownBlock { window.isHidden = true }
        let vc = AolaChatViewController(slug: "test-shop")
        var loads = 0
        vc.performLoad = { [unowned vc] _ in
            loads += 1
            return vc.webView.loadHTMLString("<html><body>hi</body></html>", baseURL: URL(string: chatURL))
        }
        return (vc, host, { loads })
    }

    /// The visitor leaves while the page is still loading, and comes back to the
    /// same controller: the stopped load starts again, the chat is not left blank.
    func testShownAgainAfterLeavingMidLoadLoadsTheChatAgain() async throws {
        let (vc, host, loads) = keptChat()
        show(vc, in: host)
        XCTAssertEqual(loads(), 1)
        XCTAssertTrue(vc.webView.isLoading, "test setup: the first load is in flight")
        leave(vc) // in the same turn: the load is stopped
        show(vc, in: host)
        try await waitForPage(vc)
        XCTAssertEqual(loads(), 2)
        let text = await bodyText(vc)
        XCTAssertEqual(text, "hi", "the chat stays blank")
        XCTAssertFalse(vc.webView.isHidden)
        XCTAssertFalse(vc.isShowingRetry)
    }

    /// A page that failed to load (no network) tries again when the chat comes back.
    func testShownAgainAfterAFailedLoadTriesAgain() {
        let host = UIViewController()
        let window = UIWindow(frame: UIScreen.main.bounds)
        window.rootViewController = host
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        let vc = AolaChatViewController(slug: "test-shop")
        var loads = 0
        vc.performLoad = { _ in loads += 1; return nil } // no network
        show(vc, in: host)
        vc.webView(vc.webView, didFailProvisionalNavigation: nil, withError: NSError(domain: NSURLErrorDomain, code: NSURLErrorNotConnectedToInternet))
        XCTAssertTrue(vc.isShowingRetry)
        leave(vc)
        show(vc, in: host)
        XCTAssertEqual(loads, 2)
        XCTAssertFalse(vc.isShowingRetry)
    }

    /// A chat that finished loading is not loaded again when it comes back.
    func testShownAgainAfterTheChatLoadedDoesNotLoadAgain() async throws {
        let (vc, host, loads) = keptChat()
        show(vc, in: host)
        try await waitForPage(vc)
        leave(vc)
        show(vc, in: host)
        try await Task.sleep(nanoseconds: 300_000_000)
        XCTAssertEqual(loads(), 1)
        XCTAssertFalse(vc.webView.isLoading)
        let text = await bodyText(vc)
        XCTAssertEqual(text, "hi")
    }

    private func retryButton(in vc: AolaChatViewController) -> UIButton? {
        func find(_ v: UIView) -> UIButton? {
            if let b = v as? UIButton, b.accessibilityLabel == "Retry" { return b }
            for sub in v.subviews { if let b = find(sub) { return b } }
            return nil
        }
        return find(vc.view)
    }

    /// Fires the button's registered touch-up-inside actions (as UIKit would on a tap).
    /// `sendActions(for:)` does not deliver on a button outside a real touch in this runtime.
    private func tap(_ button: UIButton) {
        for target in button.allTargets {
            for name in button.actions(forTarget: target, forControlEvent: .touchUpInside) ?? [] {
                _ = (target as AnyObject).perform(Selector(name))
            }
        }
    }

    func testRetryShownOnFailureAndReloads() {
        let vc = AolaChatViewController(slug: "test-shop")
        var loads = 0
        vc.performLoad = { _ in loads += 1; return nil } // no network
        let window = UIWindow(frame: UIScreen.main.bounds)
        window.rootViewController = vc
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        vc.loadViewIfNeeded()
        XCTAssertEqual(loads, 1)
        XCTAssertFalse(vc.isShowingRetry)
        guard let button = retryButton(in: vc) else { return XCTFail("no retry button") }
        XCTAssertTrue(button.isHidden)
        vc.webView(vc.webView, didFailProvisionalNavigation: nil, withError: NSError(domain: NSURLErrorDomain, code: NSURLErrorNotConnectedToInternet))
        XCTAssertTrue(vc.isShowingRetry)
        XCTAssertFalse(button.isHidden)
        tap(button)
        XCTAssertEqual(loads, 2)
        XCTAssertFalse(vc.isShowingRetry)
        XCTAssertTrue(button.isHidden)
    }

    func testCancelledErrorDoesNotShowRetry() {
        let vc = AolaChatViewController(slug: "test-shop")
        vc.performLoad = { _ in nil } // no network
        vc.loadViewIfNeeded()
        vc.webView(vc.webView, didFailProvisionalNavigation: nil, withError: NSError(domain: NSURLErrorDomain, code: NSURLErrorCancelled))
        XCTAssertFalse(vc.isShowingRetry)
    }

    private var body: [String: String] {
        ["type": "aola:open", "url": "https://example.com/e/1", "item_id": "a1", "kind": "event"]
    }
}
