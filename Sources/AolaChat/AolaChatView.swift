import SwiftUI

/// A SwiftUI view that shows your business's chat.
public struct AolaChatView: UIViewControllerRepresentable {
    private let slug: String
    private let ref: String?
    private let onCardTap: ((AolaCard) -> Bool)?

    /// Creates the chat view.
    ///
    /// - Parameters:
    ///   - slug: Your business's chat name, for example `"my-shop"`.
    ///   - ref: An optional label saying where in your app the chat was opened.
    ///     Defaults to `"ios"`.
    ///   - onCardTap: Called when the visitor taps an event or product card.
    ///     Return `true` if your app handled it; otherwise the card's page opens outside the chat.
    public init(slug: String, ref: String? = nil, onCardTap: ((AolaCard) -> Bool)? = nil) {
        self.slug = slug
        self.ref = ref
        self.onCardTap = onCardTap
    }

    public func makeUIViewController(context: Context) -> AolaChatViewController {
        let controller = AolaChatViewController(slug: slug, ref: ref)
        controller.onCardTap = onCardTap
        return controller
    }

    public func updateUIViewController(_ controller: AolaChatViewController, context: Context) {
        controller.onCardTap = onCardTap
    }
}
