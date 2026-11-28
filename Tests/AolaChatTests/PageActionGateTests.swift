import XCTest
import WebKit
@testable import AolaChat

/// A hostile chat page, with no visitor tap, tries to open things outside the app
/// and to fire the card handler: a flood, a script click loop, and while hidden.
@MainActor
final class PageActionGateTests: XCTestCase {
    private let card = "{type:'aola:open',url:'https://example.com/e/'+i,item_id:'a'+i,kind:'event'}"

    func testMessageFloodCallsHandlerAtMostOncePerSecond() async throws {
        let page = OfflinePage(cardResult: true)
        defer { page.close() }
        try await page.load("<p>hi</p>")
        await page.js("for (let i = 0; i < 2000; i++) webkit.messageHandlers.aola.postMessage(\(card)); 1")
        await page.drain()
        XCTAssertGreaterThanOrEqual(page.cards.count, 1, page.deliveryReport)
        XCTAssertAtMostOncePerSecond(page.cards.map(\.at))
        XCTAssertTrue(page.opened.isEmpty)
    }

    func testMessageFloodWithoutHandlerOpensOutsideAtMostOncePerSecond() async throws {
        let page = OfflinePage(cardResult: nil)
        defer { page.close() }
        try await page.load("<p>hi</p>")
        await page.js("for (let i = 0; i < 300; i++) webkit.messageHandlers.aola.postMessage(\(card)); 1")
        await page.drain()
        XCTAssertGreaterThanOrEqual(page.opened.count, 1, page.deliveryReport)
        XCTAssertAtMostOncePerSecond(page.opened.map(\.at))
    }

    /// A script `a.click()` reaches the policy as `.linkActivated`, like a tap.
    func testScriptClickLoopOpensOutsideAtMostOncePerSecond() async throws {
        let page = OfflinePage(cardResult: nil)
        defer { page.close() }
        try await page.load("""
            <a id=l href="tel:+10000000000">x</a>
            <script>window.clicks = 0; window.timer = setInterval(() => { document.getElementById('l').click(); clicks++ }, 100)</script>
            """)
        try await page.waitUntil(2.5) { false }
        await page.js("clearInterval(timer); 1")
        await page.drain()
        XCTAssertGreaterThanOrEqual(page.opened.count, 1)
        XCTAssertAtMostOncePerSecond(page.opened.map(\.at))
    }

    /// The bridge answers only while the page is at a chat address.
    func testBridgeSilentOncePageLeavesTheChatPath() async throws {
        let page = OfflinePage(cardResult: true)
        defer { page.close() }
        try await page.load("<p>hi</p>")
        await page.js("history.pushState({}, '', '/w/v1/x'); 1")
        XCTAssertEqual(page.vc.webView.url?.path, "/w/v1/x")
        await page.js("for (let i = 0; i < 3; i++) webkit.messageHandlers.aola.postMessage(\(card)); 1")
        await page.drain()
        XCTAssertEqual(page.cards.count, 0)
    }

    /// A sheet over the chat (SwiftUI `.sheet`, UIKit's default `present`) leaves the
    /// chat in the window, for example the app's own item screen opened from a card.
    /// (In this test runner UIKit never finishes a transition, so the sheet can't be
    /// dismissed here; the chat's state is the one a shown sheet leaves.)
    private func assertNothingHappensUnderASheet(_ style: UIModalPresentationStyle) async throws {
        let page = OfflinePage(cardResult: false)
        defer { page.close() }
        try await page.load("<a id=l href=\"tel:+10000000000\">x</a>")
        let sheet = UIViewController()
        sheet.modalPresentationStyle = style
        page.host.present(sheet, animated: false)
        try await page.waitUntil(3) { page.vc.presentedViewController != nil }
        XCTAssertNotNil(page.vc.presentedViewController, "a parent's presentation is reported to the chat")
        XCTAssertNotNil(page.vc.viewIfLoaded?.window, "the chat stays in the window")
        await page.js("""
            window.i = 0;
            window.t = setInterval(() => { const i = window.i++;
              document.getElementById('l').click(); webkit.messageHandlers.aola.postMessage(\(card)) }, 150); 1
            """)
        try await page.waitUntil(1.6) { false }
        await page.js("clearInterval(t); 1")
        await page.drain()
        XCTAssertEqual(page.cards.count, 0, "card handler called under a sheet")
        XCTAssertEqual(page.opened.count, 0, "opened outside under a sheet")
    }

    func testNothingHappensUnderAPageSheet() async throws {
        try await assertNothingHappensUnderASheet(.pageSheet)
    }

    func testNothingHappensUnderAFormSheet() async throws {
        try await assertNothingHappensUnderASheet(.formSheet)
    }

    /// Off screen, like a tab that is not selected or a chat under a pushed screen.
    /// The same page and script then act once it is back on screen, so the quiet
    /// before it is the gate's doing, not a broken setup.
    func testNothingHappensWhileOffScreen() async throws {
        let page = OfflinePage(cardResult: false)
        defer { page.close() }
        try await page.load("<a id=l href=\"tel:+10000000000\">x</a>")
        let script = """
            document.getElementById('l').click();
            for (let i = 0; i < 20; i++) webkit.messageHandlers.aola.postMessage(\(card)); 1
            """
        page.vc.view.removeFromSuperview() // still a child, still alive
        XCTAssertNil(page.vc.viewIfLoaded?.window)
        await page.js(script)
        await page.drain()
        try await page.waitUntil(0.3) { false } // the link click reaches the policy asynchronously
        XCTAssertEqual(page.cards.count, 0)
        XCTAssertEqual(page.opened.count, 0)

        page.host.view.addSubview(page.vc.view)
        await page.js(script)
        // The click and the messages share one limit: at least one of them acts.
        try await page.waitUntil(3) { !page.cards.isEmpty || !page.opened.isEmpty }
        XCTAssertGreaterThanOrEqual(page.cards.count + page.opened.count, 1,
                                    "back on screen the page can act again; \(page.deliveryReport)")
    }
}
