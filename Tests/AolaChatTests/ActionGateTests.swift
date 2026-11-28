import XCTest
@testable import AolaChat

@MainActor
final class ActionGateTests: XCTestCase {
    private final class Clock { var now: TimeInterval = 100 }

    private func make(_ clock: Clock) -> ActionGate {
        let gate = ActionGate()
        gate.now = { clock.now }
        return gate
    }

    func testAtMostOneActionPerSecond() {
        let clock = Clock()
        let gate = make(clock)
        XCTAssertTrue(gate.allowsAction(chatOnScreen: true))
        XCTAssertFalse(gate.allowsAction(chatOnScreen: true))
        clock.now = 100.999
        XCTAssertFalse(gate.allowsAction(chatOnScreen: true))
        clock.now = 101
        XCTAssertTrue(gate.allowsAction(chatOnScreen: true))
        clock.now = 101.5
        XCTAssertFalse(gate.allowsAction(chatOnScreen: true))
        clock.now = 102
        XCTAssertTrue(gate.allowsAction(chatOnScreen: true))
    }

    func testOffScreenDroppedWithoutUsingTheLimit() {
        let gate = make(Clock())
        XCTAssertFalse(gate.allowsAction(chatOnScreen: false))
        XCTAssertFalse(gate.allowsAction(chatOnScreen: false))
        XCTAssertTrue(gate.allowsAction(chatOnScreen: true))
    }

    func testDefaultClockCountsSeconds() async throws {
        let gate = ActionGate()
        XCTAssertTrue(gate.allowsAction(chatOnScreen: true))
        XCTAssertFalse(gate.allowsAction(chatOnScreen: true))
        try await Task.sleep(nanoseconds: 1_050_000_000)
        XCTAssertTrue(gate.allowsAction(chatOnScreen: true))
    }

    /// The default reads the window's own scene; no scene is not active.
    func testDefaultReadsTheSceneState() throws {
        let gate = ActionGate()
        XCTAssertFalse(gate.isSceneActive(nil))
        let window = UIWindow(frame: UIScreen.main.bounds)
        window.rootViewController = UIViewController()
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        let scene = try XCTUnwrap(window.windowScene)
        XCTAssertEqual(gate.isSceneActive(scene), scene.activationState == .foregroundActive)
        // Whether the runner's scene is in the foreground depends on the machine.
        try XCTSkipUnless(scene.activationState == .foregroundActive, "the runner's scene is not foreground-active")
        XCTAssertTrue(gate.isSceneActive(scene))
    }
}
