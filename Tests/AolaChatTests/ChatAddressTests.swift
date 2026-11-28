import XCTest
@testable import AolaChat

final class ChatAddressTests: XCTestCase {
    func testBuildsFullAddress() {
        XCTAssertEqual(ChatAddress.url(slug: "my-shop", ref: nil, preferredLanguages: ["ka-GE", "en"])?.absoluteString,
                       "https://chat.aola.ai/c/my-shop?app=1&ref=ios&lang=ka")
    }

    func testCustomRefKeptInvalidRefFallsBack() {
        XCTAssertTrue(ChatAddress.url(slug: "my-shop", ref: "ios_v2", preferredLanguages: [])!.absoluteString.hasSuffix("?app=1&ref=ios_v2"))
        XCTAssertTrue(ChatAddress.url(slug: "my-shop", ref: "Bad Ref!", preferredLanguages: [])!.absoluteString.hasSuffix("?app=1&ref=ios"))
    }

    func testOddLanguageOmitted() {
        for langs in [[], ["1x"], ["k"], ["<script>"]] {
            XCTAssertFalse(ChatAddress.url(slug: "my-shop", ref: nil, preferredLanguages: langs)!.absoluteString.contains("lang="), "\(langs)")
        }
    }

    func testInvalidSlugGivesNil() {
        for s in ["", "a", "-shop", "shop-", "Shop", "my_shop", "my/shop", "../x", String(repeating: "a", count: 41), "shop?x=1", "shop#x"] {
            XCTAssertNil(ChatAddress.url(slug: s, ref: nil, preferredLanguages: []), s)
        }
    }
}
