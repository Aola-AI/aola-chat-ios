import Foundation
import os

enum ChatAddress {
    static let host = "chat.aola.ai"
    static let defaultRef = "ios"
    /// A chat's slug, without anchors: 3 to 40 of `a-z`, `0-9` and `-`, not starting or ending with `-`.
    static let slugPattern = "[a-z0-9][a-z0-9-]{1,38}[a-z0-9]"

    private static let log = Logger(subsystem: "ai.aola.chat", category: "AolaChat")

    private static func matches(_ value: String, _ pattern: String) -> Bool {
        value.range(of: pattern, options: .regularExpression) != nil
    }

    /// Builds `https://chat.aola.ai/c/<slug>?app=1&ref=<ref>&lang=<xx>`.
    /// Returns nil (and logs once, without the slug) when the slug is invalid.
    static func url(slug: String, ref: String?, preferredLanguages: [String]) -> URL? {
        guard matches(slug, "^" + slugPattern + "$") else {
            log.error("AolaChat: invalid slug")
            return nil
        }
        var safeRef = defaultRef
        if let ref = ref, matches(ref, "^[a-z0-9_-]{1,40}$") { safeRef = ref }

        var items = [
            URLQueryItem(name: "app", value: "1"),
            URLQueryItem(name: "ref", value: safeRef),
        ]
        if let first = preferredLanguages.first {
            let lang = String(first.prefix(2)).lowercased()
            if matches(lang, "^[a-z]{2}$") { items.append(URLQueryItem(name: "lang", value: lang)) }
        }

        var components = URLComponents()
        components.scheme = "https"
        components.host = host
        components.path = "/c/" + slug
        components.queryItems = items
        return components.url
    }
}
