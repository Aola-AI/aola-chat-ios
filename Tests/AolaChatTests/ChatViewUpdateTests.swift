import XCTest
import SwiftUI
@testable import AolaChat

private final class ChatModel: ObservableObject {
    @Published var slug = "a-shop"
    @Published var ref: String?
    @Published var userToken: String?
    @Published var tick = 0
}

private struct ChatPane: View {
    @ObservedObject var model: ChatModel
    let prepare: (AolaChatViewController) -> Void
    var body: some View {
        VStack {
            Text("\(model.tick)")
            AolaChatView(slug: model.slug, ref: model.ref, userToken: model.userToken, onCardTap: nil, prepare: prepare)
        }
    }
}

/// The same SwiftUI view identity shows another business: the chat must follow.
@MainActor
final class ChatViewUpdateTests: XCTestCase {
    private var requests: [URL] = []
    private var controllers: [AolaChatViewController] = []

    private func show(_ model: ChatModel) async throws {
        let pane = ChatPane(model: model) { [unowned self] vc in
            controllers.append(vc)
            vc.performLoad = { [unowned self] in requests.append($0.url!); return nil } // no network
        }
        let window = UIWindow(frame: UIScreen.main.bounds)
        window.rootViewController = UIHostingController(rootView: pane)
        window.makeKeyAndVisible()
        addTeardownBlock { window.isHidden = true }
        try await waitUntil { self.requests.count == 1 }
        XCTAssertEqual(requests.first?.path, "/c/a-shop")
    }

    private func waitUntil(_ timeout: TimeInterval = 3, _ condition: () -> Bool) async throws {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition() && Date() < deadline { try await Task.sleep(nanoseconds: 20_000_000) }
    }

    func testSlugChangeLoadsTheNewChat() async throws {
        let model = ChatModel()
        try await show(model)
        model.slug = "b-shop"
        try await waitUntil { self.requests.count == 2 }
        XCTAssertEqual(controllers.count, 1, "SwiftUI kept the same controller")
        XCTAssertEqual(requests.last?.path, "/c/b-shop")
    }

    func testRefChangeLoadsTheNewAddress() async throws {
        let model = ChatModel()
        try await show(model)
        model.ref = "order-help"
        try await waitUntil { self.requests.count == 2 }
        XCTAssertEqual(requests.last?.path, "/c/a-shop")
        XCTAssertTrue(requests.last?.query?.contains("ref=order-help") == true, "\(requests)")
    }

    func testOtherUpdatesDoNotReload() async throws {
        let model = ChatModel()
        try await show(model)
        model.tick += 1
        try await waitUntil(0.5) { false }
        XCTAssertEqual(requests.count, 1)
    }

    func testInvalidNewSlugShowsNothing() async throws {
        let model = ChatModel()
        try await show(model)
        let vc = try XCTUnwrap(controllers.first)
        model.slug = "Bad!"
        try await waitUntil { vc.webView.isHidden }
        XCTAssertTrue(vc.webView.isHidden, "the previous business's chat is still shown")
        XCTAssertEqual(requests.count, 1)
    }

    func testTokenChangeReloadsTheSameController() async throws {
        let model = ChatModel(); try await show(model)
        model.userToken = "aaaa.bbbb.cccc"
        try await waitUntil { self.requests.count == 2 }
        XCTAssertEqual(controllers.count, 1)
        XCTAssertEqual(requests.last?.fragment, "id=aaaa.bbbb.cccc")
        model.userToken = nil
        try await waitUntil { self.requests.count == 3 }
        XCTAssertNil(requests.last?.fragment)
    }

    func testSameTokenDoesNotReload() async throws {
        let model = ChatModel(); try await show(model)
        model.userToken = "aaaa.bbbb.cccc"
        try await waitUntil { self.requests.count == 2 }
        model.tick += 1
        try await waitUntil(0.5) { false }
        XCTAssertEqual(requests.count, 2)
    }
}
