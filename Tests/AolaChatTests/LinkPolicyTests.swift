import XCTest
@testable import AolaChat

final class LinkPolicyTests: XCTestCase {
    func testChatPageAccepted() {
        for u in ["https://chat.aola.ai/c/my-shop", "HTTPS://Chat.Aola.AI/c/my-shop", "https://chat.aola.ai:443/c/my-shop"] {
            XCTAssertTrue(LinkPolicy.isChatPage(URL(string: u)), u)
        }
    }

    func testLookAlikesRefused() {
        for u in ["http://chat.aola.ai/c/my-shop", "https://chat.aola.ai.evil.com/", "https://evil.com/?https://chat.aola.ai",
                  "https://chat.aola.ai@evil.com/", "https://user:pw@chat.aola.ai/", "https://chat.aola.ai:8443/", "https://xchat.aola.ai/",
                  "https://chat.aola.ai./", "javascript:alert(1)", "file:///etc/hosts", "data:text/html,hi", "about:blank"] {
            XCTAssertFalse(LinkPolicy.isChatPage(URL(string: u)), u)
        }
        XCTAssertFalse(LinkPolicy.isChatPage(nil))
    }

    func testOnlyChatPagePathsAccepted() {
        for u in ["https://chat.aola.ai/c/my-shop", "https://chat.aola.ai/c/my-shop?app=1&ref=ios&lang=ka",
                  "https://chat.aola.ai/c/other-shop", "https://chat.aola.ai/c/abc", "https://chat.aola.ai/c/my-shop#top",
                  "https://chat.aola.ai/c/" + String(repeating: "a", count: 40)] {
            XCTAssertTrue(LinkPolicy.isChatPage(URL(string: u)), u)
        }
        for u in ["https://chat.aola.ai", "https://chat.aola.ai/", "https://chat.aola.ai/?c=my-shop", "https://chat.aola.ai/w/v1/x",
                  "https://chat.aola.ai/c", "https://chat.aola.ai/c/", "https://chat.aola.ai/c/a/b", "https://chat.aola.ai/c/my-shop/",
                  "https://chat.aola.ai/c/my-shop/x", "https://chat.aola.ai/c/Bad", "https://chat.aola.ai/c/x", "https://chat.aola.ai/c/-shop",
                  "https://chat.aola.ai/c/my_shop", "https://chat.aola.ai/c/my%2Dshop", "https://chat.aola.ai/c/a%2Fb",
                  "https://chat.aola.ai/C/my-shop", "https://chat.aola.ai//c/my-shop", "https://chat.aola.ai/x/c/my-shop",
                  "https://chat.aola.ai/c/../w/x", "https://chat.aola.ai/c/" + String(repeating: "a", count: 41)] {
            XCTAssertFalse(LinkPolicy.isChatPage(URL(string: u)), u)
        }
    }

    func testLookAlikesRefusedOnAChatPath() {
        for u in ["http://chat.aola.ai/c/my-shop", "https://chat.aola.ai.evil.com/c/my-shop", "https://evil.com/c/my-shop",
                  "https://chat.aola.ai@evil.com/c/my-shop", "https://user:pw@chat.aola.ai/c/my-shop", "https://chat.aola.ai:8443/c/my-shop",
                  "https://xchat.aola.ai/c/my-shop", "https://chat.aola.ai./c/my-shop"] {
            XCTAssertFalse(LinkPolicy.isChatPage(URL(string: u)), u)
        }
    }

    /// Backslash and scheme-only tricks that some parsers read as a different host.
    func testBackslashAndOpaqueTricksRefused() {
        for u in ["https://chat.aola.ai\\@evil.com", "https://evil.com\\@chat.aola.ai", "https:chat.aola.ai",
                  "https://chat.aola.ai\\@evil.com/c/my-shop", "https://evil.com\\@chat.aola.ai/c/my-shop"] {
            XCTAssertFalse(LinkPolicy.isChatPage(URL(string: u)), u)
        }
    }

    /// Spellings WebKit resolves to the very same host and port, so refusing them
    /// would only break a real redirect: `%2E` is a dot, and a leading zero is still 443.
    func testSpellingsOfTheSameHostAccepted() {
        for u in ["https://chat%2Eaola.ai/c/test-shop", "https://chat.aola.ai:0443/c/test-shop"] {
            XCTAssertTrue(LinkPolicy.isChatPage(URL(string: u)), u)
        }
    }

    /// The slug of a chat page, which the policy compares with the page shown; nil for
    /// anything that is not a chat page.
    func testChatSlug() {
        XCTAssertEqual(LinkPolicy.chatSlug(URL(string: "https://chat.aola.ai/c/my-shop?app=1&ref=ios")), "my-shop")
        XCTAssertEqual(LinkPolicy.chatSlug(URL(string: "HTTPS://Chat.Aola.AI:443/c/other-shop#top")), "other-shop")
        for u in ["https://chat.aola.ai/w/v1/x", "https://evil.com/c/my-shop", "https://chat.aola.ai/c/my-shop/",
                  "http://chat.aola.ai/c/my-shop", "https://chat.aola.ai@evil.com/c/my-shop"] {
            XCTAssertNil(LinkPolicy.chatSlug(URL(string: u)), u)
        }
        XCTAssertNil(LinkPolicy.chatSlug(nil))
    }

    func testOutsideOnlySafeSchemes() {
        for u in ["https://x.ge/a", "HTTPS://x.ge", "mailto:a@b.ge", "tel:+995555"] {
            XCTAssertNotNil(LinkPolicy.outsideURL(URL(string: u)!), u)
        }
        for u in ["http://x.ge", "javascript:alert(1)", "intent://x#Intent;end", "file:///x", "data:text/html,x", "myapp://open", "sms:1", "ftp://x"] {
            XCTAssertNil(LinkPolicy.outsideURL(URL(string: u)!), u)
        }
    }

    func testChatPageWithATokenFragmentIsStillTheChat() {
        let url = URL(string: "https://chat.aola.ai/c/test-shop?app=1&ref=ios#id=aaaa.bbbb.cccc")
        XCTAssertEqual(LinkPolicy.chatSlug(url), "test-shop")
        XCTAssertTrue(BridgeGate.accepts(isMainFrame: true, originProtocol: "https", originHost: "chat.aola.ai", currentURL: url))
    }
}
