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
        XCTAssertGreaterThanOrEqual(page.cards.count, 1)
        XCTAssertAtMostOncePerSecond(page.cards.map(\.at))
        XCTAssertTrue(page.opened.isEmpty)
    }

    func testMessageFloodWithoutHandlerOpensOutsideAtMostOncePerSecond() async throws {
        let page = OfflinePage(cardResult: nil)
        defer { page.close() }
        try await page.load("<p>hi</p>")
        await page.js("for (let i = 0; i < 300; i++) webkit.messageHandlers.aola.postMessage(\(card)); 1")
        await page.drain()
        XCTAssertGreaterThanOrEqual(page.opened.count, 1)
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
        XCTAssertLessThanOrEqual(page.opened.count, 3)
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

    /// Off screen, like a tab that is not selected or a chat under a pushed screen.
    func testNothingHappensWhileOffScreen() async throws {
        let page = OfflinePage(cardResult: false)
        defer { page.close() }
        try await page.load("<a id=l href=\"tel:+10000000000\">x</a>")
        page.vc.view.removeFromSuperview() // still a child, still alive
        XCTAssertNil(page.vc.viewIfLoaded?.window)
        for _ in 0..<5 {
            await page.js("""
                document.getElementById('l').click();
                for (let i = 0; i < 20; i++) webkit.messageHandlers.aola.postMessage(\(card)); 1
                """)
            try await page.waitUntil(0.25) { false }
        }
        await page.drain()
        XCTAssertEqual(page.cards.count, 0)
        XCTAssertEqual(page.opened.count, 0)
    }
}
