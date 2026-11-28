import XCTest
import WebKit
@testable import AolaChat

/// A chat controller in a window showing an inline HTML page, with real WebKit and
/// no network: the page's base URL is a chat page, so it passes the navigation
/// policy and has the chat origin. Outside opens and card taps are recorded with
/// the monotonic time they happened.
@MainActor
final class OfflinePage {
    static let baseURL = URL(string: "https://chat.aola.ai/c/test-shop")!

    let vc = AolaChatViewController(slug: "Bad!") // loads nothing itself
    let host = UIViewController()
    let window = UIWindow(frame: UIScreen.main.bounds)
    private(set) var opened: [(url: URL, at: TimeInterval)] = []
    private(set) var cards: [(card: AolaCard, at: TimeInterval)] = []

    /// - Parameter cardResult: what `onCardTap` returns; nil leaves no handler set.
    init(cardResult: Bool?) {
        vc.openOutside = { [unowned self] in opened.append(($0, ProcessInfo.processInfo.systemUptime)) }
        if let result = cardResult {
            vc.onCardTap = { [unowned self] in cards.append(($0, ProcessInfo.processInfo.systemUptime)); return result }
        }
        window.rootViewController = host
        window.makeKeyAndVisible()
        host.addChild(vc)
        host.view.addSubview(vc.view)
        vc.view.frame = host.view.bounds
        vc.didMove(toParent: host)
    }

    func load(_ body: String) async throws {
        vc.webView.loadHTMLString("<html><body>\(body)</body></html>", baseURL: Self.baseURL)
        try await waitUntil(10) { !self.vc.webView.isLoading && self.vc.webView.url != nil }
        XCTAssertEqual(vc.webView.url, Self.baseURL, "offline page did not load")
    }

    @discardableResult
    func js(_ script: String) async -> String {
        await withCheckedContinuation { c in
            vc.webView.evaluateJavaScript(script) { r, e in c.resume(returning: String(describing: r ?? e as Any)) }
        }
    }

    /// Waits until messages the page has already posted have reached the app:
    /// script replies come back on the same ordered channel.
    func drain() async {
        await js("1")
        await js("1")
    }

    func waitUntil(_ timeout: TimeInterval, _ condition: () -> Bool) async throws {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition() && Date() < deadline { try await Task.sleep(nanoseconds: 20_000_000) }
    }

    func close() {
        vc.webView.stopLoading()
        window.isHidden = true
    }
}

/// Fails if any two times are less than about a second apart.
func XCTAssertAtMostOncePerSecond(_ times: [TimeInterval], file: StaticString = #filePath, line: UInt = #line) {
    for (a, b) in zip(times, times.dropFirst()) where b - a < 0.95 {
        XCTFail("\(times.count) actions; two were \(Int((b - a) * 1000)) ms apart", file: file, line: line)
        return
    }
}
