import XCTest
@testable import AolaChat

@MainActor
final class ActionGateTests: XCTestCase {
    private final class Clock { var now: TimeInterval = 100 }

    private func make(_ clock: Clock, active: @escaping () -> Bool = { true }) -> ActionGate {
        let gate = ActionGate()
        gate.now = { clock.now }
        gate.isAppActive = active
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

    func testOffScreenOrInactiveDroppedWithoutUsingTheLimit() {
        let clock = Clock()
        var active = true
        let gate = make(clock, active: { active })
        XCTAssertFalse(gate.allowsAction(chatOnScreen: false))
        active = false
        XCTAssertFalse(gate.allowsAction(chatOnScreen: true))
        active = true
        XCTAssertTrue(gate.allowsAction(chatOnScreen: true))
    }

    func testDefaultClockCountsSeconds() async throws {
        let gate = ActionGate()
        gate.isAppActive = { true }
        XCTAssertTrue(gate.allowsAction(chatOnScreen: true))
        XCTAssertFalse(gate.allowsAction(chatOnScreen: true))
        try await Task.sleep(nanoseconds: 1_050_000_000)
        XCTAssertTrue(gate.allowsAction(chatOnScreen: true))
    }

    func testDefaultReadsTheAppState() {
        let gate = ActionGate()
        XCTAssertEqual(gate.isAppActive(), UIApplication.shared.applicationState == .active)
    }
}
