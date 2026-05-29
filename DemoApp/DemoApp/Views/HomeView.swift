import SwiftUI

struct HomeView: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        TabView {
            ProductListView()
                .tabItem { Label("Products", systemImage: "square.grid.2x2") }

            CartView()
                .tabItem { Label("Cart", systemImage: "cart") }
                .badge(appState.cartCount)

            ProfileView()
                .tabItem { Label("Profile", systemImage: "person") }
        }
    }
}

#Preview {
    HomeView()
        .environment(AppState())
}
