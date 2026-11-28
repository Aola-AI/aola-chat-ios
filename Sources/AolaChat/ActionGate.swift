import UIKit

/// Decides whether the page may make the app act now: open something outside
/// the chat or call the card handler. The page can fake a link tap and post
/// messages without one, so actions run only while the chat is on screen, and
/// at most one per second; the rest are dropped.
@MainActor
final class ActionGate {
    static let interval: TimeInterval = 1.0

    /// Monotonic seconds, only to time the gap between two actions on the device.
    /// The privacy manifest declares it (system boot time, reason 35F9.1). Replaced in tests.
    var now: () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }

    /// Whether a window's scene is in the foreground and active. Per scene, so
    /// another active window of the app (iPad) doesn't count. Replaced in tests.
    var isSceneActive: (UIWindowScene?) -> Bool = { $0?.activationState == .foregroundActive }

    private var lastAction: TimeInterval?

    /// True if one action may run now; it then counts toward the limit.
    func allowsAction(chatOnScreen: Bool) -> Bool {
        guard chatOnScreen else { return false }
        let t = now()
        if let last = lastAction, t - last < Self.interval { return false }
        lastAction = t
        return true
    }
}
