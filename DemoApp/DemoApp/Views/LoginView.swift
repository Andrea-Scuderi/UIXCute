import SwiftUI

struct LoginView: View {
    @Environment(AppState.self) private var appState
    @State private var email = ""
    @State private var password = ""
    @State private var showError = false

    var body: some View {
        VStack(spacing: 0) {
            Spacer()

            VStack(spacing: 8) {
                Image(systemName: "bag.fill")
                    .font(.system(size: 64))
                    .foregroundStyle(.blue)
                Text("ShopDemo")
                    .font(.largeTitle.bold())
                Text("Sign in to continue")
                    .foregroundStyle(.secondary)
            }

            Spacer().frame(height: 48)

            VStack(spacing: 14) {
                TextField("Email", text: $email)
                    .textInputAutocapitalization(.never)
                    .keyboardType(.emailAddress)
                    .textContentType(.emailAddress)
                    .padding()
                    .background(Color(.systemGray6))
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .accessibilityIdentifier("email_field")

                SecureField("Password", text: $password)
                    .textContentType(.password)
                    .padding()
                    .background(Color(.systemGray6))
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .accessibilityIdentifier("password_field")

                if showError {
                    Text("Invalid email or password. Try user@example.com / password123")
                        .foregroundStyle(.red)
                        .font(.caption)
                        .multilineTextAlignment(.center)
                        .accessibilityIdentifier("login_error")
                }

                Button(action: login) {
                    Text("Sign In")
                        .frame(maxWidth: .infinity)
                        .padding()
                        .background(.blue)
                        .foregroundStyle(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                        .font(.headline)
                }
                .accessibilityIdentifier("login_button")
            }
            .padding(.horizontal, 32)

            Spacer()
        }
    }

    private func login() {
        if email == "user@example.com" && password == "password123" {
            appState.username = "Alex Smith"
            appState.isLoggedIn = true
            showError = false
        } else {
            showError = true
        }
    }
}

#Preview {
    LoginView()
        .environment(AppState())
}
