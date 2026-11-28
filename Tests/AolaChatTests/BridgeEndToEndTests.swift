import XCTest
import WebKit
@testable import AolaChat

/// Real WebKit, no network: the page is an inline HTML string whose base URL
/// is the chat page, so it passes the navigation policy and has the chat origin.
@MainActor
final class BridgeEndToEndTests: XCTestCase {
    private let post = "window.webkit.messageHandlers.aola.postMessage({type:'aola:open',url:'https://example.com/e/1',item_id:'a1b2c3d4',kind:'event'}); 1"

    func testHandlerRegisteredAndCardDeliveredThroughRealWebKit() async throws {
        let page = OfflinePage(cardResult: true)
        defer { page.close() }
        try await page.load("hi")
        let type = await page.js("typeof window.webkit.messageHandlers.aola")
        XCTAssertEqual(type, "object")
        await page.js(post)
        try await page.waitUntil(3) { !page.cards.isEmpty }
        XCTAssertEqual(page.cards.count, 1, page.deliveryReport)
        XCTAssertEqual(page.cards.first?.card.itemId, "a1b2c3d4")
        XCTAssertEqual(page.cards.first?.card.url.absoluteString, "https://example.com/e/1")
    }

    /// The handler runs on the main thread, once per tap (the test class is main-actor
    /// isolated, so a call from another thread would trap).
    func testHandlerRunsOnTheMainThreadOnce() async throws {
        let page = OfflinePage(cardResult: nil)
        defer { page.close() }
        var threads: [Bool] = []
        page.vc.onCardTap = { _ in threads.append(Thread.isMainThread); return true }
        try await page.load("hi")
        await page.js(post)
        try await page.waitUntil(3) { !threads.isEmpty }
        await page.drain()
        XCTAssertEqual(threads, [true], page.deliveryReport)
    }

    func testSubframeMessageIgnored() async throws {
        let page = OfflinePage(cardResult: true)
        defer { page.close() }
        try await page.load("hi")
        // A same-origin about:blank iframe posts the same message. The script reports
        // whether the iframe really had the handler and posted.
        let posted = await page.js("""
            var f = document.createElement('iframe'); document.body.appendChild(f);
            var h = f.contentWindow.webkit && f.contentWindow.webkit.messageHandlers.aola;
            if (h) { h.postMessage({type:'aola:open',url:'https://example.com/e/1',item_id:'a1b2c3d4',kind:'event'}); }
            String(!!h)
            """)
        XCTAssertEqual(posted, "true", "the iframe has no handler: the test proves nothing")
        await page.drain()
        XCTAssertEqual(page.cards.count, 0)
        // Sanity: the main frame still works in the same page.
        await page.js(post)
        try await page.waitUntil(3) { !page.cards.isEmpty }
        XCTAssertEqual(page.cards.count, 1, page.deliveryReport)
    }

    func testNoMessagesAfterRemoval() async throws {
        let page = OfflinePage(cardResult: true)
        defer { page.close() }
        try await page.load("hi")
        page.vc.willMove(toParent: nil)
        page.vc.view.removeFromSuperview()
        page.vc.removeFromParent()
        await page.js(post)
        await page.drain()
        XCTAssertEqual(page.cards.count, 0)
    }
}
