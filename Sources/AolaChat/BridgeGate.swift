import Foundation

/// Decides whether a message from the page may be handled at all.
enum BridgeGate {
    static func accepts(isMainFrame: Bool, originProtocol: String, originHost: String, currentURL: URL?) -> Bool {
        isMainFrame
            && originProtocol.lowercased() == "https"
            && originHost.lowercased() == ChatAddress.host
            && LinkPolicy.isChatPage(currentURL)
    }
}
