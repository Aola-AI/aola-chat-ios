import XCTest
@testable import AolaChat

final class CardMessageTests: XCTestCase {
    func testParsesValidCard() {
        let c = AolaCard.parse(["type": "aola:open", "url": "https://shop.example.ge/e/1", "item_id": "a1b2c3d4", "kind": "event"])
        XCTAssertEqual(c, AolaCard(url: URL(string: "https://shop.example.ge/e/1")!, itemId: "a1b2c3d4", kind: .event))
    }

    func testParsesProductKindAndUppercaseScheme() {
        let c = AolaCard.parse(["type": "aola:open", "url": "HTTPS://Shop.Example.ge/p/1", "item_id": "p_1-x", "kind": "product"])
        XCTAssertEqual(c?.kind, .product)
        XCTAssertEqual(c?.itemId, "p_1-x")
    }

    func testHostileMessagesIgnored() {
        let bad: [Any] = [
            "not a dict", ["type": "other", "url": "https://x.ge", "item_id": "a", "kind": "event"],
            ["type": "aola:open", "url": "javascript:alert(1)", "item_id": "a", "kind": "event"],
            ["type": "aola:open", "url": "http://x.ge", "item_id": "a", "kind": "event"],
            ["type": "aola:open", "url": "https://", "item_id": "a", "kind": "event"],
            ["type": "aola:open", "url": "intent://x", "item_id": "a", "kind": "event"],
            ["type": "aola:open", "url": "https://x.ge", "item_id": "A B", "kind": "event"],
            ["type": "aola:open", "url": "https://x.ge", "item_id": "a", "kind": "listing"],
            ["type": "aola:open", "url": 5, "item_id": "a", "kind": "event"],
            ["type": "aola:open", "url": "https://x.ge/" + String(repeating: "a", count: 5000), "item_id": "a", "kind": "event"],
            ["type": "aola:open", "url": "https://x.ge", "item_id": "", "kind": "event"],
            ["type": "aola:open", "url": "https://x.ge", "item_id": String(repeating: "a", count: 65), "kind": "event"],
            ["type": "aola:open", "url": "https://x.ge", "kind": "event"],
            ["type": "aola:open", "url": "https://x.ge", "item_id": "a", "kind": "event", "extra": Date()],
        ]
        for b in bad { XCTAssertNil(AolaCard.parse(b), "\(b)") }
    }

    func testUserInfoAndOddCharactersRejected() {
        for u in ["https://a@b.ge", "https://a:b@c.ge", "https://shop.ge@evil.com", "https://x.ge\\@evil.com",
                  "https://x.ge/a\nb", "https://x.ge/a\u{0}b"] {
            XCTAssertNil(AolaCard.parse(["type": "aola:open", "url": u, "item_id": "a", "kind": "event"]), u)
        }
    }

    func testHugeOrNestedBodiesRejected() {
        let huge = String(repeating: "a", count: 3_000_000)
        XCTAssertNil(AolaCard.parse(["type": "aola:open", "url": "https://x.ge", "item_id": "a", "kind": "event", "pad": huge]))
        XCTAssertNil(AolaCard.parse(["type": "aola:open", "url": "https://x.ge/" + huge, "item_id": "a", "kind": "event"]))
        var nested: Any = ["x"]
        for _ in 0..<5000 { nested = [nested] }
        XCTAssertNil(AolaCard.parse(["type": "aola:open", "url": "https://x.ge", "item_id": "a", "kind": "event", "n": nested]))
        var many: [String: Any] = ["type": "aola:open", "url": "https://x.ge", "item_id": "a", "kind": "event"]
        for i in 0..<20 { many["k\(i)"] = "v" }
        XCTAssertNil(AolaCard.parse(many))
    }
}
