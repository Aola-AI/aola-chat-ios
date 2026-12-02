import SwiftUI
import AolaChat

@main
struct ExampleApp: App {
    var body: some Scene {
        WindowGroup { HomeView() }
    }
}

struct HomeView: View {
    @State private var showChat = false
    // Your server's token for the signed-in customer; fetch a fresh one each time. nil signs no one in.
    @State private var userToken: String?

    var body: some View {
        VStack(spacing: 16) {
            Text("My shop").font(.largeTitle)
            Button("Chat with us") { showChat = true }
        }
        .sheet(isPresented: $showChat) {
            // Replace "my-shop" with the last part of your chat's own page link.
            AolaChatView(slug: "my-shop", userToken: userToken)
        }
    }
}
