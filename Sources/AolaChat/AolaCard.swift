import Foundation

/// An event or product card the visitor tapped in the chat.
///
/// Your app receives it so it can open the matching screen: route by `url`, after
/// checking its host.
public struct AolaCard: Equatable, Sendable {
    /// The item's page on your website. Always an absolute `https` URL with a host; it
    /// may carry extra query parameters (tracking ones, for example). Treat it as
    /// untrusted: check its host, then open your own screen for it the way your app
    /// handles links to your website.
    public let url: URL
    /// Aola's short id for the item, for your logs. It is not your catalog's id: to open
    /// your own screen, use `url`. 1 to 64 characters from `a-z`, `0-9`, `_` and `-`.
    public let itemId: String
    /// Whether the card is an event or a product.
    public let kind: Kind

    /// The type of item a card shows. The chat page sends only these two.
    public enum Kind: String, Sendable {
        case event, product
    }

    internal init(url: URL, itemId: String, kind: Kind) {
        self.url = url
        self.itemId = itemId
        self.kind = kind
    }

    private static let maxBytes = 4096
    private static let maxItemIdBytes = 64
    /// The only keys a card message has, and the most UTF-16 units each value may have.
    private static let fields: [(key: String, maxLength: Int)] = [
        ("type", 32), ("url", 4096), ("item_id", 64), ("kind", 16),
    ]

    /// Validates a message body from the page. Returns nil for anything unexpected.
    internal static func parse(_ body: Any) -> AolaCard? {
        // The body is hostile and may be huge. Look at it as Foundation objects
        // first: casts to NSDictionary and NSString copy nothing, and `length` reads
        // no characters. Nothing is bridged to Swift until every part is known small.
        guard let dict = body as? NSDictionary,
              // Exactly the four keys: any other key fails without being read.
              dict.count == fields.count
        else { return nil }
        var strings: [String: String] = [:]
        for (key, maxLength) in fields {
            guard let value = dict[key] as? NSString, value.length <= maxLength else { return nil }
            strings[key] = value as String
        }
        guard strings["type"] == "aola:open",
              let urlString = strings["url"], urlString.utf8.count <= maxBytes,
              let itemId = strings["item_id"], itemId.utf8.count <= maxItemIdBytes,
              let kindString = strings["kind"],
              let kind = Kind(rawValue: kindString),
              itemId.range(of: #"\A[a-z0-9_-]{1,64}\z"#, options: .regularExpression) != nil,
              !urlString.unicodeScalars.contains(where: { $0 == "\\" || $0.value < 0x20 || $0.value == 0x7F }),
              // Final gate: the whole (now small) message is at most 4 KB as JSON.
              let data = try? JSONSerialization.data(withJSONObject: strings),
              data.count <= maxBytes,
              let url = URL(string: urlString),
              let c = URLComponents(url: url, resolvingAgainstBaseURL: false),
              c.scheme?.lowercased() == "https",
              let host = c.host, !host.isEmpty,
              c.user == nil, c.password == nil
        else { return nil }
        return AolaCard(url: url, itemId: itemId, kind: kind)
    }
}
