import Foundation

/// An event or product card the visitor tapped in the chat.
///
/// Your app receives it so it can open the matching screen.
public struct AolaCard: Equatable, Sendable {
    /// The web address of the item. Always an absolute `https` URL with a host.
    public let url: URL
    /// Your identifier for the item: 1 to 64 characters from `a-z`, `0-9`, `_` and `-`.
    public let itemId: String
    /// Whether the card is an event or a product.
    public let kind: Kind

    /// The type of item a card shows.
    public enum Kind: String, Sendable {
        case event, product
    }

    internal init(url: URL, itemId: String, kind: Kind) {
        self.url = url
        self.itemId = itemId
        self.kind = kind
    }

    private static let maxBytes = 4096

    /// Validates a message body from the page. Returns nil for anything unexpected.
    internal static func parse(_ body: Any) -> AolaCard? {
        guard JSONSerialization.isValidJSONObject(body),
              let data = try? JSONSerialization.data(withJSONObject: body),
              data.count <= maxBytes,
              let dict = body as? [String: Any],
              dict["type"] as? String == "aola:open",
              let urlString = dict["url"] as? String,
              let itemId = dict["item_id"] as? String,
              let kindString = dict["kind"] as? String,
              let kind = Kind(rawValue: kindString),
              itemId.range(of: #"\A[a-z0-9_-]{1,64}\z"#, options: .regularExpression) != nil,
              let url = URL(string: urlString),
              let c = URLComponents(url: url, resolvingAgainstBaseURL: false),
              c.scheme?.lowercased() == "https",
              let host = c.host, !host.isEmpty
        else { return nil }
        return AolaCard(url: url, itemId: itemId, kind: kind)
    }
}
