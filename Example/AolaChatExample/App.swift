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

    var body: some View {
        VStack(spacing: 16) {
            Text("My shop").font(.largeTitle)
            Button("Chat with us") { showChat = true }
        }
        .sheet(isPresented: $showChat) {
            // Replace "my-shop" with the last part of your chat's own page link.
            AolaChatView(slug: "my-shop")
        }
    }
}
