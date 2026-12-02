import XCTest
import AolaChat

@MainActor
final class PublicAPITests: XCTestCase {
    /// 1.0.0 call forms still compile, and the 1.1.0 forms are exactly C10's.
    func testCallFormsCompile() {
        _ = AolaChatView(slug: "my-shop")
        _ = AolaChatView(slug: "my-shop", ref: "help")
        _ = AolaChatView(slug: "my-shop") { _ in true }
        _ = AolaChatView(slug: "my-shop", ref: "help", onCardTap: { _ in false })
        _ = AolaChatView(slug: "my-shop", userToken: "aaaa.bbbb.cccc")
        _ = AolaChatView(slug: "my-shop", ref: nil, userToken: nil) { _ in true }
        _ = AolaChatViewController(slug: "my-shop")
        _ = AolaChatViewController(slug: "my-shop", ref: "help")
        _ = AolaChatViewController(slug: "my-shop", ref: nil, userToken: "aaaa.bbbb.cccc")
        let _: @MainActor () async -> Void = AolaChat.signOut
    }
}
