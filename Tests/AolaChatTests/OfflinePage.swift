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

    /// Loads the page and returns once it can act (see `waitForChatPage`), or fails
    /// saying what is missing.
    func load(_ body: String, file: StaticString = #filePath, line: UInt = #line) async throws {
        vc.webView.loadHTMLString("<html><body>\(body)</body></html>", baseURL: Self.baseURL)
        try await waitForChatPage(vc.webView, at: Self.baseURL, sceneOf: window, file: file, line: line)
    }

    @discardableResult
    func js(_ script: String) async -> String {
        await evaluate(vc.webView, script)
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

    /// What stopped the page's messages, and whether the chat could act, for a test
    /// whose card or outside open did not arrive.
    var deliveryReport: String {
        let dropped = vc.droppedMessages
        return "messages refused by the bridge gate: \(dropped.refused), unreadable: \(dropped.unreadable), "
            + "dropped by the action gate: \(dropped.gated); chat in a window: \(vc.viewIfLoaded?.window != nil), "
            + "page hidden: \(vc.webView.isHidden), presented over: \(vc.presentedViewController != nil), "
            + "scene: \(sceneState(vc.viewIfLoaded?.window?.windowScene))"
    }

    func close() {
        vc.webView.stopLoading()
        window.isHidden = true
    }
}

/// A real-WebKit test's starting point that did not hold in time. Thrown, so the
/// test stops there instead of failing later for a reason it can't see.
struct PageNotReady: Error, CustomStringConvertible {
    let description: String
}

/// Whether a page has passed `waitForChatPage` in this test run.
@MainActor private var aPageWasReady = false

/// Waits until the page a test loaded can act, or fails at the caller's line naming
/// each precondition that did not hold in time, and throws:
/// - the web view finished loading `url`;
/// - scripts run in that page and its bridge handler is there. Until the page
///   commits, scripts run in the empty first document a web view starts with
///   (`about:blank`, no origin), whose messages the bridge rightly refuses, while
///   `url` already reports the requested address;
/// - with a window given, its scene is in the foreground and active, as the action
///   gate requires.
///
/// The first page of a run waits longest: on a cold simulator WebKit's processes
/// launch slowly (on CI the first page took up to about 100 s, later ones under 15 s).
///
/// The failure is recorded before the throw: a test that throws while a load is in
/// flight can have its error reported as one WebKit throws inside as the page closes.
@MainActor
func waitForChatPage(_ webView: WKWebView, at url: URL, sceneOf window: UIWindow? = nil,
                     file: StaticString = #filePath, line: UInt = #line) async throws {
    let timeout: TimeInterval = aPageWasReady ? 60 : 180
    let deadline = Date().addingTimeInterval(timeout)
    while true {
        var missing: [String] = []
        if webView.isLoading || webView.url != url {
            missing.append("the page did not finish loading (isLoading: \(webView.isLoading), "
                           + "url: \(webView.url?.absoluteString ?? "nil"))")
        } else {
            // Asked only once the load is over: until then the empty first document answers.
            let href = await evaluate(webView, "location.href")
            if href != url.absoluteString { missing.append("scripts run in \(href), not in the page") }
            let handler = await evaluate(webView, "typeof (window.webkit && window.webkit.messageHandlers.aola)")
            if handler != "object" { missing.append("the bridge handler is missing (typeof: \(handler))") }
        }
        if let window, window.windowScene?.activationState != .foregroundActive {
            missing.append("the window's scene is \(sceneState(window.windowScene)), not foregroundActive")
        }
        if missing.isEmpty {
            aPageWasReady = true
            return
        }
        guard Date() < deadline else {
            let notReady = PageNotReady(description: "page not ready after \(Int(timeout)) s: "
                                        + missing.joined(separator: "; "))
            XCTFail(notReady.description, file: file, line: line)
            throw notReady
        }
        try await Task.sleep(nanoseconds: 20_000_000)
    }
}

/// Runs a script in the page; returns its result, or the error, as text.
@MainActor
func evaluate(_ webView: WKWebView, _ script: String) async -> String {
    await withCheckedContinuation { c in
        webView.evaluateJavaScript(script) { r, e in c.resume(returning: String(describing: r ?? e as Any)) }
    }
}

@MainActor
func sceneState(_ scene: UIScene?) -> String {
    guard let scene else { return "none" }
    switch scene.activationState {
    case .foregroundActive: return "foregroundActive"
    case .foregroundInactive: return "foregroundInactive"
    case .background: return "background"
    case .unattached: return "unattached"
    @unknown default: return "state \(scene.activationState.rawValue)"
    }
}

/// Fails if any two times are less than about a second apart.
func XCTAssertAtMostOncePerSecond(_ times: [TimeInterval], file: StaticString = #filePath, line: UInt = #line) {
    for (a, b) in zip(times, times.dropFirst()) where b - a < 0.95 {
        XCTFail("\(times.count) actions; two were \(Int((b - a) * 1000)) ms apart", file: file, line: line)
        return
    }
}
