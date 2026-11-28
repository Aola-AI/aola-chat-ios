// Live test against the real chat page. It skips unless AOLA_TEST_SLUG is set.
// xcodebuild forwards only TEST_RUNNER_-prefixed variables into the simulator
// test process (prefix stripped), so run it as:
//   TEST_RUNNER_AOLA_TEST_SLUG=<slug> xcodebuild test -scheme AolaChat \
//     -destination 'platform=iOS Simulator,name=iPhone 17' -only-testing:AolaChatTests/LiveBridgeTests
import XCTest
import WebKit
@testable import AolaChat

@MainActor
final class LiveBridgeTests: XCTestCase, WKNavigationDelegate {
    private var finished: XCTestExpectation?

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        finished?.fulfill()
    }

    func testBridgeDeliversCardFromRealPage() async throws {
        guard let slug = ProcessInfo.processInfo.environment["AOLA_TEST_SLUG"], !slug.isEmpty else {
            throw XCTSkip("AOLA_TEST_SLUG is not set")
        }
        let vc = AolaChatViewController(slug: slug)
        let got = expectation(description: "card")
        var received: AolaCard?
        vc.onCardTap = { card in received = card; got.fulfill(); return true }
        let window = UIWindow(frame: UIScreen.main.bounds)
        window.rootViewController = vc
        window.makeKeyAndVisible()
        vc.loadViewIfNeeded()

        // Wait for the page to finish loading.
        let deadline = Date().addingTimeInterval(30)
        while vc.webView.isLoading || vc.webView.url == nil {
            if Date() > deadline { XCTFail("page did not load"); return }
            try await Task.sleep(nanoseconds: 200_000_000)
        }

        let js = "window.webkit.messageHandlers.aola.postMessage({type:'aola:open',url:'https://example.com/e/1',item_id:'a1b2c3d4',kind:'event'})"
        _ = try? await vc.webView.evaluateJavaScript(js)
        await fulfillment(of: [got], timeout: 5)
        XCTAssertEqual(received?.itemId, "a1b2c3d4")
        XCTAssertEqual(received?.kind, .event)
        XCTAssertEqual(received?.url.absoluteString, "https://example.com/e/1")
    }
}
