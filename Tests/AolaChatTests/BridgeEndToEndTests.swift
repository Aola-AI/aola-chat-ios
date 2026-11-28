import XCTest
import WebKit
@testable import AolaChat

/// Real WebKit, no network: the page is an inline HTML string whose base URL
/// is the chat page, so it passes the navigation policy and has the chat origin.
@MainActor
final class BridgeEndToEndTests: XCTestCase {
    private let post = "window.webkit.messageHandlers.aola.postMessage({type:'aola:open',url:'https://example.com/e/1',item_id:'a1b2c3d4',kind:'event'}); 1"

    private func evalJS(_ wv: WKWebView, _ js: String) async -> String {
        await withCheckedContinuation { c in
            wv.evaluateJavaScript(js) { r, e in c.resume(returning: String(describing: r ?? e as Any)) }
        }
    }

    /// An embedded chat controller showing an offline page on the chat origin.
    private func makeEmbedded() async throws -> (AolaChatViewController, UIViewController, UIWindow) {
        let host = UIViewController()
        let window = UIWindow(frame: UIScreen.main.bounds)
        window.rootViewController = host
        window.makeKeyAndVisible()
        let vc = AolaChatViewController(slug: "Bad!") // loads nothing itself
        host.addChild(vc)
        host.view.addSubview(vc.view)
        vc.didMove(toParent: host)
        vc.webView.loadHTMLString("<html><body>hi</body></html>", baseURL: URL(string: "https://chat.aola.ai/c/test-shop")!)
        let deadline = Date().addingTimeInterval(10)
        while vc.webView.isLoading || vc.webView.url == nil {
            if Date() > deadline { XCTFail("offline page did not load"); break }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        return (vc, host, window)
    }

    func testHandlerRegisteredAndCardDeliveredThroughRealWebKit() async throws {
        let (vc, _, window) = try await makeEmbedded()
        defer { window.isHidden = true }
        var cards: [AolaCard] = []
        vc.onCardTap = { cards.append($0); return true }
        let type = await evalJS(vc.webView, "typeof window.webkit.messageHandlers.aola")
        XCTAssertEqual(type, "object")
        _ = await evalJS(vc.webView, post)
        try await Task.sleep(nanoseconds: 300_000_000)
        XCTAssertEqual(cards.count, 1)
        XCTAssertEqual(cards.first?.itemId, "a1b2c3d4")
        XCTAssertEqual(cards.first?.url.absoluteString, "https://example.com/e/1")
    }

    func testSubframeMessageIgnored() async throws {
        let (vc, _, window) = try await makeEmbedded()
        defer { window.isHidden = true }
        var calls = 0
        vc.onCardTap = { _ in calls += 1; return true }
        // A same-origin about:blank iframe posts the same message.
        _ = await evalJS(vc.webView, """
            var f = document.createElement('iframe'); document.body.appendChild(f);
            var h = f.contentWindow.webkit && f.contentWindow.webkit.messageHandlers.aola;
            if (h) { h.postMessage({type:'aola:open',url:'https://example.com/e/1',item_id:'a1b2c3d4',kind:'event'}); }
            1
            """)
        try await Task.sleep(nanoseconds: 500_000_000)
        XCTAssertEqual(calls, 0)
        // Sanity: the main frame still works in the same page.
        _ = await evalJS(vc.webView, post)
        try await Task.sleep(nanoseconds: 300_000_000)
        XCTAssertEqual(calls, 1)
    }

    func testNoMessagesAfterRemoval() async throws {
        let (vc, _, window) = try await makeEmbedded()
        defer { window.isHidden = true }
        var calls = 0
        vc.onCardTap = { _ in calls += 1; return true }
        vc.willMove(toParent: nil)
        vc.view.removeFromSuperview()
        vc.removeFromParent()
        _ = await evalJS(vc.webView, post)
        try await Task.sleep(nanoseconds: 500_000_000)
        XCTAssertEqual(calls, 0)
    }
}
