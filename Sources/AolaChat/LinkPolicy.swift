import Foundation

enum LinkPolicy {
    /// True only for https://chat.aola.ai (port 443 or none), no credentials.
    static func isChatPage(_ url: URL?) -> Bool {
        guard let url = url,
              let c = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return false }
        return c.scheme?.lowercased() == "https"
            && c.host?.lowercased() == ChatAddress.host
            && c.user == nil && c.password == nil
            && (c.port == nil || c.port == 443)
    }

    /// The URL if it may be opened outside the chat (https, mailto, tel), else nil.
    static func outsideURL(_ url: URL) -> URL? {
        guard let scheme = url.scheme?.lowercased() else { return nil }
        return ["https", "mailto", "tel"].contains(scheme) ? url : nil
    }
}
