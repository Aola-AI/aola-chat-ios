import XCTest
import WebKit
@testable import AolaChat

/// The harness's page wait: long for the run's first page, shorter once warm, and
/// short for good after a wait timed out, so a run with broken WebKit still ends,
/// with every test's reason, within CI's job time limit.
@MainActor
final class ReadyBudgetTests: XCTestCase {
    func testBudgetIsLongFirstThenWarmAndShortAfterATimeout() {
        let budget = ReadyBudget()
        XCTAssertEqual(budget.timeout, 180)
        budget.pageWasReady()
        XCTAssertEqual(budget.timeout, 60)
        budget.waitTimedOut()
        XCTAssertEqual(budget.timeout, 20)
        budget.pageWasReady()
        XCTAssertEqual(budget.timeout, 20, "a timeout sticks for the run")

        let coldThenBroken = ReadyBudget()
        coldThenBroken.waitTimedOut()
        XCTAssertEqual(coldThenBroken.timeout, 20)
    }

    /// The wait itself records its timeout, and the next wait uses the short budget.
    /// Its own budget, in tenths of a second: the run's shared one is untouched.
    func testAWaitThatTimesOutMakesTheNextOneShort() async throws {
        // Only the wait's own XCTFail is expected; this test's assertions still fail.
        let options = XCTExpectedFailure.Options()
        options.issueMatcher = { $0.compactDescription.hasPrefix("failed - page not ready") }
        XCTExpectFailure("a web view that loads nothing is never ready", options: options)

        let budget = ReadyBudget(first: 0.3, warm: 0.2, afterTimeout: 0.05)
        let webView = WKWebView(frame: .zero) // loads nothing
        var reasons: [String] = []
        for _ in 0..<2 {
            do {
                try await waitForChatPage(webView, at: OfflinePage.baseURL, budget: budget)
                XCTFail("ready without a page")
            } catch let notReady as PageNotReady {
                reasons.append(notReady.description)
            }
        }
        XCTAssertEqual(reasons.count, 2)
        XCTAssertTrue(reasons.first?.hasPrefix("page not ready after 0.3 s: ") == true, "\(reasons)")
        XCTAssertTrue(reasons.last?.hasPrefix("page not ready after 0.05 s (a short wait") == true, "\(reasons)")
        XCTAssertTrue(budget.aWaitTimedOut)
        XCTAssertFalse(ReadyBudget.shared.aWaitTimedOut, "the run's budget was changed")
    }

    func testSameAddressAsWebKitWritesItBack() throws {
        let page = try XCTUnwrap(URL(string: "https://chat.aola.ai/c/test-shop?app=1&ref=ios"))
        XCTAssertTrue(sameAddress(page, page))
        XCTAssertTrue(sameAddress(URL(string: "https://chat.aola.ai/"), try XCTUnwrap(URL(string: "https://chat.aola.ai"))))
        XCTAssertTrue(sameAddress(URL(string: "HTTPS://Chat.Aola.ai/c/test-shop?app=1&ref=ios"), page))
        XCTAssertFalse(sameAddress(nil, page))
        XCTAssertFalse(sameAddress(URL(string: "about:blank"), page))
        XCTAssertFalse(sameAddress(URL(string: "https://chat.aola.ai/c/test-shop"), page))
        XCTAssertFalse(sameAddress(URL(string: "https://chat.aola.ai/c/other-shop?app=1&ref=ios"), page))
    }
}
