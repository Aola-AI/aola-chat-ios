import Foundation

enum LinkPolicy {
    /// The path of a chat page, `/c/<slug>`, as sent (percent-encoded): nothing after the slug.
    private static let chatPath = "\\A/c/" + ChatAddress.slugPattern + "\\z"

    /// True only for a chat page: `https://chat.aola.ai/c/<slug>` (port 443 or none,
    /// no credentials, no further path; any query). Another business's chat is a chat
    /// page too (an old slug redirects to the new one); other paths on the host are not.
    static func isChatPage(_ url: URL?) -> Bool {
        guard let url = url,
              let c = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return false }
        return c.scheme?.lowercased() == "https"
            && c.host?.lowercased() == ChatAddress.host
            && c.user == nil && c.password == nil
            && (c.port == nil || c.port == 443)
            && c.percentEncodedPath.range(of: chatPath, options: .regularExpression) != nil
    }

    /// The URL if it may be opened outside the chat (https, mailto, tel), else nil.
    static func outsideURL(_ url: URL) -> URL? {
        guard let scheme = url.scheme?.lowercased() else { return nil }
        return ["https", "mailto", "tel"].contains(scheme) ? url : nil
    }
}
