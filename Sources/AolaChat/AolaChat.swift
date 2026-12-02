import WebKit

/// What acts on every chat in your app at once.
@available(iOSApplicationExtension, unavailable)
public enum AolaChat {
    /// Signs the customer out of the chat on this device.
    ///
    /// ```swift
    /// await AolaChat.signOut()
    /// ```
    ///
    /// Stop passing the customer's `userToken` first: an `AolaChatView` that still has it
    /// signs them straight back in on its next update.
    ///
    /// Every open chat drops its page first. Then every kind of website data for chat.aola.ai
    /// (records named `aola.ai` or `chat.aola.ai`) is removed from the default website data
    /// store, which your app's own web views share; other sites' data is kept. Then the open
    /// chats load again as guests.
    @MainActor public static func signOut() async {
        // No page of the signed-in customer is alive while the data goes, so no script can
        // save it again.
        signOutsInFlight += 1
        for controller in controllers.allObjects { controller.beginSignOut() }
        await removeChatData()
        signOutsInFlight -= 1
        // Chats load again only after the last removal, chats opened meanwhile included.
        guard signOutsInFlight == 0 else { return }
        for controller in controllers.allObjects { controller.endSignOut() }
    }

    /// Sign-outs still removing data. While one is, no chat loads: a page that boots now
    /// could read the signed-in record before it goes and save it again after.
    @MainActor internal private(set) static var signOutsInFlight = 0

    /// Replaced in tests. Default: removes every data type of the default store's records
    /// that `isChatRecord` matches.
    @MainActor internal static var removeChatData: @MainActor () async -> Void = removeChatRecords

    /// C10: WebKit names a record by its site, `aola.ai`; one named by its host,
    /// `chat.aola.ai`, matches too.
    internal static func isChatRecord(displayName: String) -> Bool {
        displayName == "aola.ai" || displayName.contains("chat.aola.ai")
    }

    /// Every chat controller, held weakly, so `signOut()` reaches the open ones.
    @MainActor private static let controllers = NSHashTable<AolaChatViewController>.weakObjects()

    @MainActor internal static func register(_ controller: AolaChatViewController) {
        controllers.add(controller)
    }

    @MainActor private static func removeChatRecords() async {
        let store = WKWebsiteDataStore.default()
        let types = WKWebsiteDataStore.allWebsiteDataTypes()
        let records = await store.dataRecords(ofTypes: types)
        await store.removeData(ofTypes: types, for: records.filter { isChatRecord(displayName: $0.displayName) })
    }
}
