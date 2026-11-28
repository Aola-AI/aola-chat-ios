import XCTest
@testable import AolaChat

/// Counts reads of a tripwire string's characters.
private final class ReadCounter: @unchecked Sendable { var reads = 0 }

/// A string of the given length whose characters are never stored, and whose
/// every character read is counted, so a test can show the parser never copied
/// or scanned it. Swift can't subclass NSString, so the class is made at run time.
private func tripwire(length: Int) -> (NSString, ReadCounter) {
    let counter = ReadCounter()
    let name = "AolaTestTripwire" + UUID().uuidString.replacingOccurrences(of: "-", with: "")
    guard let cls = objc_allocateClassPair(NSString.self, name, 0) else { fatalError("class pair") }
    let len: @convention(block) (AnyObject) -> Int = { _ in length }
    let char: @convention(block) (AnyObject, Int) -> unichar = { _, _ in counter.reads += 1; return 0x61 }
    let chars: @convention(block) (AnyObject, UnsafeMutablePointer<unichar>, NSRange) -> Void = { _, buffer, range in
        counter.reads += 1
        for i in 0..<range.length { buffer[i] = 0x61 }
    }
    class_addMethod(cls, #selector(getter: NSString.length), imp_implementationWithBlock(len), "Q@:")
    class_addMethod(cls, #selector(NSString.character(at:)), imp_implementationWithBlock(char), "S@:Q")
    class_addMethod(cls, #selector(NSString.getCharacters(_:range:)), imp_implementationWithBlock(chars), "v@:^S{_NSRange=QQ}")
    objc_registerClassPair(cls)
    guard let type = cls as? NSString.Type else { fatalError("not a string class") }
    return (type.init(), counter)
}

final class CardMessageTests: XCTestCase {
    private let valid: [String: String] = ["type": "aola:open", "url": "https://x.ge/e/1", "item_id": "a1", "kind": "event"]

    /// The body as WebKit hands it over: Foundation objects.
    private func body(_ fields: [String: String], _ key: String, _ value: NSString) -> NSDictionary {
        let d = NSMutableDictionary(dictionary: fields)
        d[key] = value
        return d
    }

    func testUnknownExtraKeyRejected() {
        XCTAssertNotNil(AolaCard.parse(valid))
        for extra in ["extra", "pad", "Type", "url "] {
            var fields = valid
            fields[extra] = "x"
            XCTAssertNil(AolaCard.parse(fields), extra)
        }
    }

    /// Four keys, but one of them is not a card key: rejected, as the count alone is not enough.
    func testFourKeysWithOneUnknownRejected() {
        for known in ["type", "url", "item_id", "kind"] {
            var fields = valid
            fields[known] = nil
            fields["extra"] = "x"
            XCTAssertEqual(fields.count, 4)
            XCTAssertNil(AolaCard.parse(fields), "\(known) replaced by extra")
        }
    }

    /// The whole message is at most 4096 bytes as JSON, measured as the parser does
    /// (`JSONSerialization` of the four strings): exactly 4096 passes, 4097 does not.
    func testMessageSizeBoundary() throws {
        func fields(padding: Int) -> [String: String] {
            var f = valid
            f["url"] = "https://x.ge/" + String(repeating: "a", count: padding)
            return f
        }
        let base = try JSONSerialization.data(withJSONObject: fields(padding: 0)).count
        let exact = fields(padding: 4096 - base)
        XCTAssertEqual(try JSONSerialization.data(withJSONObject: exact).count, 4096)
        XCTAssertNotNil(AolaCard.parse(exact))
        let over = fields(padding: 4097 - base)
        XCTAssertEqual(try JSONSerialization.data(withJSONObject: over).count, 4097)
        XCTAssertNil(AolaCard.parse(over))
    }

    func testTripwireCountsReads() {
        let (s, counter) = tripwire(length: 3)
        XCTAssertEqual(s.length, 3)
        XCTAssertEqual(s as String, "aaa")
        XCTAssertGreaterThan(counter.reads, 0)
    }

    func testHugePadRejectedWithoutReadingIt() {
        let (pad, counter) = tripwire(length: 64 * 1024 * 1024)
        XCTAssertNil(AolaCard.parse(body(valid, "pad", pad)))
        XCTAssertEqual(counter.reads, 0)
    }

    func testOverlongFieldRejectedBeforeReadingIt() {
        let bounds = ["type": 32, "url": 4096, "item_id": 64, "kind": 16]
        for (key, bound) in bounds {
            for length in [bound + 1, 64 * 1024 * 1024] {
                let (value, counter) = tripwire(length: length)
                XCTAssertNil(AolaCard.parse(body(valid, key, value)), "\(key) \(length)")
                XCTAssertEqual(counter.reads, 0, "\(key) \(length)")
            }
        }
    }

    func testNonStringFieldRejected() {
        for key in ["type", "url", "item_id", "kind"] {
            for value: Any in [NSNumber(value: 1), NSNull(), ["x"], ["k": "v"]] {
                var fields: [String: Any] = valid
                fields[key] = value
                XCTAssertNil(AolaCard.parse(fields), "\(key) \(value)")
            }
            var fields = valid
            fields[key] = nil
            XCTAssertNil(AolaCard.parse(fields), "missing \(key)")
        }
    }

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
            // Five keys (a fifth of any kind), and a body that is not a dictionary at all.
            ["type": "aola:open", "url": "https://x.ge", "item_id": "a", "kind": "event", "extra": "x"],
            ["aola:open", "https://x.ge", "a", "event"],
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
