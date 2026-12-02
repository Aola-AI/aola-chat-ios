import XCTest
import WebKit
@testable import AolaChat

@MainActor
final class SignOutTests: XCTestCase {
    func testChatRecordNames() {
        for n in ["aola.ai", "chat.aola.ai"] { XCTAssertTrue(AolaChat.isChatRecord(displayName: n), n) }
        for n in ["example.com", "notaola.ai", "aola.ai.example.com", ""] { XCTAssertFalse(AolaChat.isChatRecord(displayName: n), n) }
    }

    func testLivePageIsDroppedBeforeTheDataGoesThenLoadsAsAGuest() async throws {
        let realRemoval = AolaChat.removeChatData
        addTeardownBlock { AolaChat.removeChatData = realRemoval }
        let vc = AolaChatViewController(slug: "test-shop", userToken: "aaaa.bbbb.cccc")
        var requests: [URL] = []
        vc.performLoad = { requests.append($0.url!); return nil }
        let window = UIWindow(frame: UIScreen.main.bounds); window.rootViewController = vc; window.makeKeyAndVisible()
        addTeardownBlock { window.isHidden = true }
        vc.loadViewIfNeeded()
        let before = vc.webView
        var during: (swapped: Bool, hidden: Bool, loads: Int)?
        AolaChat.removeChatData = { during = (vc.webView !== before, vc.webView.isHidden, requests.count) }
        await AolaChat.signOut()
        XCTAssertEqual(during?.swapped, true); XCTAssertEqual(during?.hidden, true)
        XCTAssertEqual(during?.loads, 1, "nothing loads while the data goes")
        XCTAssertEqual(requests.count, 2); XCTAssertNil(requests.last?.fragment); XCTAssertNil(vc.userToken)
    }

    func testOffScreenChatLoadsAsAGuestWhenShownAgain() async throws {
        let realRemoval = AolaChat.removeChatData
        addTeardownBlock { AolaChat.removeChatData = realRemoval }
        let vc = AolaChatViewController(slug: "test-shop", userToken: "aaaa.bbbb.cccc")
        var requests: [URL] = []
        vc.performLoad = { requests.append($0.url!); return nil }
        vc.loadViewIfNeeded()                                // not in a window
        AolaChat.removeChatData = {}
        await AolaChat.signOut()
        XCTAssertEqual(requests.count, 1)
        let window = UIWindow(frame: UIScreen.main.bounds); window.rootViewController = vc; window.makeKeyAndVisible()
        addTeardownBlock { window.isHidden = true }
        let deadline = Date().addingTimeInterval(3)
        while requests.count < 2 && Date() < deadline { try await Task.sleep(nanoseconds: 20_000_000) }
        XCTAssertEqual(requests.count, 2); XCTAssertNil(requests.last?.fragment)
    }

    /// A page that booted during the removal could read the signed-in record before it goes.
    func testAChatOpenedDuringTheRemovalLoadsOnlyAfterIt() async throws {
        let realRemoval = AolaChat.removeChatData
        addTeardownBlock { AolaChat.removeChatData = realRemoval }
        let window = UIWindow(frame: UIScreen.main.bounds)
        addTeardownBlock { window.isHidden = true }
        var requests: [URL] = []
        var during: Int?
        AolaChat.removeChatData = {
            let vc = AolaChatViewController(slug: "test-shop")
            vc.performLoad = { requests.append($0.url!); return nil }
            window.rootViewController = vc; window.makeKeyAndVisible()
            vc.loadViewIfNeeded()
            vc.retryTapped()
            during = requests.count
        }
        await AolaChat.signOut()
        XCTAssertEqual(during, 0, "nothing loads while the data goes")
        XCTAssertEqual(requests.count, 1); XCTAssertNil(requests.last?.fragment)
    }

    func testOverlappingSignOutsReloadOnceAfterTheLastRemoval() async throws {
        let realRemoval = AolaChat.removeChatData
        addTeardownBlock { AolaChat.removeChatData = realRemoval }
        let vc = AolaChatViewController(slug: "test-shop", userToken: "aaaa.bbbb.cccc")
        var requests: [URL] = []
        vc.performLoad = { requests.append($0.url!); return nil }
        let window = UIWindow(frame: UIScreen.main.bounds); window.rootViewController = vc; window.makeKeyAndVisible()
        addTeardownBlock { window.isHidden = true }
        vc.loadViewIfNeeded()
        var removals = 0
        var loadsWhenTheSecondEnded: Int?
        AolaChat.removeChatData = {
            removals += 1
            guard removals == 1 else { return }
            // A second sign-out starts and ends while this removal is still going.
            await AolaChat.signOut()
            loadsWhenTheSecondEnded = requests.count
        }
        await AolaChat.signOut()
        XCTAssertEqual(removals, 2)
        XCTAssertEqual(loadsWhenTheSecondEnded, 1, "no reload while the first removal is still going")
        XCTAssertEqual(requests.count, 2); XCTAssertNil(requests.last?.fragment)
    }

    /// Real WebKit and the real default store, no network.
    func testSignOutRemovesChatDataAndKeepsOtherSites() async throws {
        let chat = URL(string: "https://chat.aola.ai/c/test-shop")!, other = URL(string: "https://example.com/")!
        try await store(at: chat, "localStorage.setItem('aola.signout-test','1')")
        try await store(at: other, "localStorage.setItem('aola.signout-test','1')")
        try await until(at: chat, "String(localStorage.getItem('aola.signout-test'))", is: "1")
        await AolaChat.signOut()
        try await until(at: chat, "String(localStorage.getItem('aola.signout-test'))", is: "null")
        try await until(at: other, "String(localStorage.getItem('aola.signout-test'))", is: "1")
        try await store(at: other, "localStorage.removeItem('aola.signout-test')")
    }

    // MARK: Helpers

    /// Runs a script in a page at `url` in a plain web view on the default store.
    private func store(at url: URL, _ script: String,
                       file: StaticString = #filePath, line: UInt = #line) async throws {
        let (webView, window) = try await page(at: url, file: file, line: line)
        defer { window.isHidden = true }
        _ = await evaluate(webView, script)
    }

    /// Polls the script in a page at `url` every 100 ms for up to 10 s until it returns
    /// `expected`, or fails with the last value.
    private func until(at url: URL, _ script: String, is expected: String,
                       file: StaticString = #filePath, line: UInt = #line) async throws {
        let (webView, window) = try await page(at: url, file: file, line: line)
        defer { window.isHidden = true }
        let deadline = Date().addingTimeInterval(10)
        var last = await evaluate(webView, script)
        while last != expected && Date() < deadline {
            try await Task.sleep(nanoseconds: 100_000_000)
            last = await evaluate(webView, script)
        }
        XCTAssertEqual(last, expected, "\(script) at \(url)", file: file, line: line)
    }

    /// A plain web view on the default store showing an empty page at `url` (no network),
    /// once scripts run in that page with its origin. Waits up to 60 s, then fails and throws.
    ///
    /// The web view is in a window, which keeps it alive: hide the window when done. Out of
    /// a window, the first page of a test run sometimes did not load on the simulator: no
    /// WebContent process started (5 of about 14 cold runs; none of 17 in a window).
    private func page(at url: URL, file: StaticString, line: UInt) async throws -> (WKWebView, UIWindow) {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = WKWebsiteDataStore.default()
        let window = UIWindow(frame: UIScreen.main.bounds)
        let webView = WKWebView(frame: window.bounds, configuration: config)
        window.addSubview(webView)
        window.isHidden = false
        webView.loadHTMLString("<p></p>", baseURL: url)
        let origin = "\(url.scheme ?? "")://\(url.host ?? "")"
        let deadline = Date().addingTimeInterval(60)
        var seen = "not loaded"
        while true {
            if !webView.isLoading && sameAddress(webView.url, url) {
                seen = await evaluate(webView, "location.origin")
                if seen == origin { return (webView, window) }
            }
            guard Date() < deadline else {
                window.isHidden = true
                let notReady = PageNotReady(description: "page at \(url) not ready after 60 s "
                                            + "(isLoading: \(webView.isLoading), location.origin: \(seen))")
                XCTFail(notReady.description, file: file, line: line)
                throw notReady
            }
            try await Task.sleep(nanoseconds: 20_000_000)
        }
    }
}
