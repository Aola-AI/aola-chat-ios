import XCTest
@testable import AolaChat

final class LinkPolicyTests: XCTestCase {
    func testChatPageAccepted() {
        for u in ["https://chat.aola.ai/c/x", "HTTPS://Chat.Aola.AI/c/x", "https://chat.aola.ai:443/c/x"] {
            XCTAssertTrue(LinkPolicy.isChatPage(URL(string: u)), u)
        }
    }

    func testLookAlikesRefused() {
        for u in ["http://chat.aola.ai/c/x", "https://chat.aola.ai.evil.com/", "https://evil.com/?https://chat.aola.ai",
                  "https://chat.aola.ai@evil.com/", "https://user:pw@chat.aola.ai/", "https://chat.aola.ai:8443/", "https://xchat.aola.ai/",
                  "https://chat.aola.ai./", "javascript:alert(1)", "file:///etc/hosts", "data:text/html,hi", "about:blank"] {
            XCTAssertFalse(LinkPolicy.isChatPage(URL(string: u)), u)
        }
        XCTAssertFalse(LinkPolicy.isChatPage(nil))
    }

    func testOutsideOnlySafeSchemes() {
        for u in ["https://x.ge/a", "HTTPS://x.ge", "mailto:a@b.ge", "tel:+995555"] {
            XCTAssertNotNil(LinkPolicy.outsideURL(URL(string: u)!), u)
        }
        for u in ["http://x.ge", "javascript:alert(1)", "intent://x#Intent;end", "file:///x", "data:text/html,x", "myapp://open", "sms:1", "ftp://x"] {
            XCTAssertNil(LinkPolicy.outsideURL(URL(string: u)!), u)
        }
    }
}
