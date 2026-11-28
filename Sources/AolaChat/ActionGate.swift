import UIKit

/// Decides whether the page may make the app act now: open something outside
/// the chat or call the card handler. The page can fake a link tap and post
/// messages without one, so actions run only while the chat is on screen and
/// the app is active, and at most one per second; the rest are dropped.
@MainActor
final class ActionGate {
    static let interval: TimeInterval = 1.0

    /// Monotonic seconds. Replaced in tests.
    var now: () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }

    /// Whether the app is in the foreground and active. Replaced in tests.
    @available(iOSApplicationExtension, unavailable)
    var isAppActive: () -> Bool {
        get { _isAppActive ?? { UIApplication.shared.applicationState == .active } }
        set { _isAppActive = newValue }
    }
    private var _isAppActive: (() -> Bool)?

    private var lastAction: TimeInterval?

    /// True if one action may run now; it then counts toward the limit.
    @available(iOSApplicationExtension, unavailable)
    func allowsAction(chatOnScreen: Bool) -> Bool {
        guard chatOnScreen, isAppActive() else { return false }
        let t = now()
        if let last = lastAction, t - last < Self.interval { return false }
        lastAction = t
        return true
    }
}
