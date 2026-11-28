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

    /// The page must be on the chat's own port: another port is another server.
    func testGateRefusesPageOnAnotherPort() {
        for port in [8443, 444, 80] {
            let page = URL(string: "https://chat.aola.ai:\(port)/c/my-shop")!
            XCTAssertFalse(BridgeGate.accepts(isMainFrame: true, originProtocol: "https", originHost: "chat.aola.ai", currentURL: page), "\(port)")
        }
        let own = URL(string: "https://chat.aola.ai:443/c/my-shop")!
        XCTAssertTrue(BridgeGate.accepts(isMainFrame: true, originProtocol: "https", originHost: "chat.aola.ai", currentURL: own))
    }
}
