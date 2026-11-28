import XCTest
@testable import AolaChat

final class BridgeGateTests: XCTestCase {
    func testGateOnlyMainFrameChatOrigin() {
        let page = URL(string: "https://chat.aola.ai/c/my-shop")!
        XCTAssertTrue(BridgeGate.accepts(isMainFrame: true, originProtocol: "https", originHost: "chat.aola.ai", currentURL: page))
        XCTAssertTrue(BridgeGate.accepts(isMainFrame: true, originProtocol: "HTTPS", originHost: "Chat.Aola.AI", currentURL: page))
        XCTAssertFalse(BridgeGate.accepts(isMainFrame: false, originProtocol: "https", originHost: "chat.aola.ai", currentURL: page))
        XCTAssertFalse(BridgeGate.accepts(isMainFrame: true, originProtocol: "https", originHost: "evil.com", currentURL: page))
        XCTAssertFalse(BridgeGate.accepts(isMainFrame: true, originProtocol: "http", originHost: "chat.aola.ai", currentURL: page))
        XCTAssertFalse(BridgeGate.accepts(isMainFrame: true, originProtocol: "https", originHost: "chat.aola.ai", currentURL: URL(string: "https://evil.com")))
        XCTAssertFalse(BridgeGate.accepts(isMainFrame: true, originProtocol: "https", originHost: "chat.aola.ai", currentURL: nil))
    }
}
