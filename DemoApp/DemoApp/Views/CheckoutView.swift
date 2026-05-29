import SwiftUI

struct CheckoutView: View {
    let onConfirm: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var address = ""
    @State private var city = ""
    @State private var cardNumber = ""
    @State private var showValidationError = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Shipping Details") {
                    TextField("Full Name", text: $name)
                        .textContentType(.name)
                        .accessibilityIdentifier("name_field")

                    TextField("Street Address", text: $address)
                        .textContentType(.streetAddressLine1)
                        .accessibilityIdentifier("address_field")

                    TextField("City", text: $city)
                        .textContentType(.addressCity)
                        .accessibilityIdentifier("city_field")
                }

                Section("Payment") {
                    TextField("Card Number", text: $cardNumber)
                        .keyboardType(.numberPad)
                        .textContentType(.creditCardNumber)
                        .accessibilityIdentifier("card_number_field")
                }

                if showValidationError {
                    Section {
                        Text("Please fill in all fields before confirming.")
                            .foregroundStyle(.red)
                            .accessibilityIdentifier("checkout_error")
                    }
                }
            }
            .navigationTitle("Checkout")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .accessibilityIdentifier("cancel_checkout_button")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Confirm Order") { confirmOrder() }
                        .font(.headline)
                        .accessibilityIdentifier("confirm_button")
                }
            }
        }
    }

    private func confirmOrder() {
        guard !name.isEmpty, !address.isEmpty, !city.isEmpty, !cardNumber.isEmpty else {
            showValidationError = true
            return
        }
        dismiss()
        onConfirm()
    }
}

#Preview {
    CheckoutView(onConfirm: {})
}
