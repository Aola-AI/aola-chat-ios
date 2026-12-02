import XCTest
@testable import AolaChat

final class ChatAddressTests: XCTestCase {
    func testBuildsFullAddress() {
        XCTAssertEqual(ChatAddress.url(slug: "my-shop", ref: nil, userToken: nil, preferredLanguages: ["ka-GE", "en"])?.absoluteString,
                       "https://chat.aola.ai/c/my-shop?app=1&ref=ios&lang=ka")
    }

    func testCustomRefKeptInvalidRefFallsBack() {
        XCTAssertTrue(ChatAddress.url(slug: "my-shop", ref: "ios_v2", userToken: nil, preferredLanguages: [])!.absoluteString.hasSuffix("?app=1&ref=ios_v2"))
        XCTAssertTrue(ChatAddress.url(slug: "my-shop", ref: "Bad Ref!", userToken: nil, preferredLanguages: [])!.absoluteString.hasSuffix("?app=1&ref=ios"))
    }

    func testOddLanguageOmitted() {
        for langs in [[], ["1x"], ["k"], ["<script>"]] {
            XCTAssertFalse(ChatAddress.url(slug: "my-shop", ref: nil, userToken: nil, preferredLanguages: langs)!.absoluteString.contains("lang="), "\(langs)")
        }
    }

    func testInvalidSlugGivesNil() {
        for s in ["", "a", "-shop", "shop-", "Shop", "my_shop", "my/shop", "../x", String(repeating: "a", count: 41), "shop?x=1", "shop#x"] {
            XCTAssertNil(ChatAddress.url(slug: s, ref: nil, userToken: nil, preferredLanguages: []), s)
        }
    }

    func testTokenGoesInTheFragmentUnchanged() {
        let url = ChatAddress.url(slug: "my-shop", ref: nil, userToken: "aB1-_.aB1-_.aB1-_", preferredLanguages: ["ka-GE"])!
        XCTAssertEqual(url.absoluteString, "https://chat.aola.ai/c/my-shop?app=1&ref=ios&lang=ka#id=aB1-_.aB1-_.aB1-_")
        XCTAssertEqual(url.query, "app=1&ref=ios&lang=ka")
    }

    func testNoOrEmptyTokenGivesThe100Address() {
        for token in [nil, ""] as [String?] {
            XCTAssertEqual(ChatAddress.url(slug: "my-shop", ref: nil, userToken: token, preferredLanguages: ["ka"])?.absoluteString,
                           "https://chat.aola.ai/c/my-shop?app=1&ref=ios&lang=ka")
        }
    }

    func testLongestTokenKeptOneByteMoreDropped() {
        let longest = String(repeating: "a", count: 4092) + ".b.c"          // 4096 bytes
        XCTAssertEqual(ChatAddress.url(slug: "my-shop", ref: nil, userToken: longest, preferredLanguages: [])?.fragment, "id=" + longest)
        XCTAssertNil(ChatAddress.url(slug: "my-shop", ref: nil, userToken: "a" + longest, preferredLanguages: [])?.fragment)
    }

    func testMalformedTokenDroppedQueryUnchanged() {
        for t in ["a.b", "a.b.c.d", "a..c", ".b.c", "a.b.", "a b.c.d", "a#b.c.d", "a&x=1.b.c", "a%41.b.c",
                  "a+b.c.d", "a/b.c.d", "a=.b.c", "ä.b.c", "a.b.c\n"] {
            let url = ChatAddress.url(slug: "my-shop", ref: nil, userToken: t, preferredLanguages: [])
            XCTAssertNil(url?.fragment, "case \(t.count) chars")   // never print the token itself
            XCTAssertEqual(url?.query, "app=1&ref=ios")
        }
    }
}
