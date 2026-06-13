import SwiftUI

struct ProfileView: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 16) {
                        Image(systemName: "person.circle.fill")
                            .font(.system(size: 56))
                            .foregroundStyle(.blue)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(appState.username)
                                .font(.title3.bold())
                                .accessibilityIdentifier("profile_username")
                            Text("user@example.com")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .accessibilityIdentifier("profile_email")
                        }
                    }
                    .padding(.vertical, 8)
                }

                Section("Orders") {
                    Label("Order History", systemImage: "clock.arrow.circlepath")
                        .accessibilityIdentifier("order_history_row")
                    NavigationLink {
                        TrackOrderView()
                    } label: {
                        Label("Track Order", systemImage: "location.circle")
                    }
                    .accessibilityIdentifier("track_order_row")
                }

                Section("Settings") {
                    Label("Notifications", systemImage: "bell")
                        .accessibilityIdentifier("notifications_row")
                    Label("Payment Methods", systemImage: "creditcard")
                        .accessibilityIdentifier("payment_methods_row")
                }

                Section {
                    Button(role: .destructive) {
                        appState.isLoggedIn = false
                        appState.cartItems = []
                    } label: {
                        Label("Sign Out", systemImage: "rectangle.portrait.and.arrow.right")
                    }
                    .accessibilityIdentifier("sign_out_button")
                }
            }
            .navigationTitle("Profile")
        }
    }
}

#Preview {
    let state = AppState()
    state.username = "Alex Smith"
    return ProfileView().environment(state)
}
