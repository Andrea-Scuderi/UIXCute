import SwiftUI

struct CartView: View {
    @Environment(AppState.self) private var appState
    @State private var showingCheckout = false
    @State private var orderConfirmed = false

    var body: some View {
        NavigationStack {
            Group {
                if appState.cartItems.isEmpty {
                    ContentUnavailableView(
                        "Cart is Empty",
                        systemImage: "cart",
                        description: Text("Browse products and add something you like")
                    )
                    .accessibilityIdentifier("empty_cart")
                } else {
                    cartContent
                }
            }
            .navigationTitle("Cart")
            .sheet(isPresented: $showingCheckout) {
                CheckoutView(onConfirm: {
                    orderConfirmed = true
                })
            }
            .alert("Order Confirmed!", isPresented: $orderConfirmed) {
                Button("Continue Shopping") {
                    appState.cartItems = []
                }
            } message: {
                Text("Your order has been placed successfully.")
            }
        }
    }

    private var cartContent: some View {
        VStack(spacing: 0) {
            List {
                ForEach(appState.cartItems) { item in
                    HStack(spacing: 12) {
                        Image(systemName: item.product.symbolName)
                            .font(.title3)
                            .frame(width: 40, height: 40)
                            .background(.blue.opacity(0.1))
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                            .foregroundStyle(.blue)

                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.product.name)
                                .font(.headline)
                            Text("Qty: \(item.quantity)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }

                        Spacer()

                        Text(item.product.price * Double(item.quantity), format: .currency(code: "USD"))
                            .font(.subheadline.bold())
                    }
                    .accessibilityIdentifier("cart_item_\(item.product.id)")
                    .swipeActions(edge: .trailing) {
                        Button(role: .destructive) {
                            appState.removeFromCart(item.product)
                        } label: {
                            Label("Remove", systemImage: "trash")
                        }
                    }
                }
            }

            VStack(spacing: 14) {
                HStack {
                    Text("Total")
                        .font(.title3)
                    Spacer()
                    Text(appState.cartTotal, format: .currency(code: "USD"))
                        .font(.title3.bold())
                        .accessibilityIdentifier("cart_total")
                }
                .padding(.horizontal)

                Button {
                    showingCheckout = true
                } label: {
                    Text("Proceed to Checkout")
                        .frame(maxWidth: .infinity)
                        .padding()
                        .background(.blue)
                        .foregroundStyle(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                        .font(.headline)
                }
                .padding(.horizontal)
                .accessibilityIdentifier("checkout_button")
            }
            .padding(.vertical, 16)
            .background(Color(.systemGray6))
        }
    }
}

#Preview {
    let state = AppState()
    state.addToCart(Product.catalog[0])
    state.addToCart(Product.catalog[2])
    return CartView().environment(state)
}
