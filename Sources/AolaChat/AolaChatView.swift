import SwiftUI

/// A SwiftUI view that shows your business's chat.
///
/// If `slug`, `ref` or `userToken` changes while the view stays on screen, for example in a
/// detail pane that shows another business, the view loads the new chat. Until
/// it has loaded, the previous chat is hidden. A new slug that is invalid shows nothing.
@available(iOSApplicationExtension, unavailable)
public struct AolaChatView: UIViewControllerRepresentable {
    private let slug: String
    private let ref: String?
    private let userToken: String?
    private let onCardTap: (@MainActor (AolaCard) -> Bool)?
    /// Runs on a new controller before it loads. Set in tests.
    private let prepare: ((AolaChatViewController) -> Void)?

    /// Creates the chat view.
    ///
    /// - Parameters:
    ///   - slug: Your business's chat name, for example `"my-shop"`.
    ///   - ref: An optional label saying where in your app the chat was opened.
    ///     Defaults to `"ios"`.
    ///   - userToken: The signed-in customer's token from your server. The chat reloads when
    ///     it changes. `nil`, or a token that is not JWT-shaped or is over 4096 bytes, signs no
    ///     one in: the chat opens as this device already has it. To sign a customer out, stop
    ///     passing the token and call `await AolaChat.signOut()`.
    ///   - onCardTap: Called on the main actor when the visitor taps an event or product card.
    ///     Return `true` if your app handled it; otherwise the card's page opens outside the chat.
    public init(slug: String, ref: String? = nil, userToken: String? = nil,
                onCardTap: (@MainActor (AolaCard) -> Bool)? = nil) {
        self.init(slug: slug, ref: ref, userToken: userToken, onCardTap: onCardTap, prepare: nil)
    }

    internal init(slug: String, ref: String?, userToken: String?, onCardTap: (@MainActor (AolaCard) -> Bool)?,
                  prepare: ((AolaChatViewController) -> Void)?) {
        self.slug = slug
        self.ref = ref
        self.userToken = userToken
        self.onCardTap = onCardTap
        self.prepare = prepare
    }

    public func makeUIViewController(context: Context) -> AolaChatViewController {
        let controller = AolaChatViewController(slug: slug, ref: ref, userToken: userToken)
        controller.onCardTap = onCardTap
        prepare?(controller)
        return controller
    }

    public func updateUIViewController(_ controller: AolaChatViewController, context: Context) {
        controller.onCardTap = onCardTap
        if controller.slug != slug || controller.ref != ref || controller.userToken != userToken {
            controller.reload(slug: slug, ref: ref, userToken: userToken)
        }
    }
}
