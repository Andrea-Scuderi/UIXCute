import SwiftUI

struct ProductDetailView: View {
    let product: Product
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss
    @State private var addedToCart = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Image(systemName: product.symbolName)
                    .font(.system(size: 110))
                    .frame(maxWidth: .infinity)
                    .padding(48)
                    .background(.blue.opacity(0.08))
                    .foregroundStyle(.blue)
                    .accessibilityIdentifier("product_image")

                VStack(alignment: .leading, spacing: 16) {
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(product.name)
                                .font(.title2.bold())
                                .accessibilityIdentifier("product_name")
                            Text(product.category)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .accessibilityIdentifier("product_category")
                        }
                        Spacer()
                        Text(product.price, format: .currency(code: "USD"))
                            .font(.title2.bold())
                            .foregroundStyle(.blue)
                            .accessibilityIdentifier("product_price")
                    }

                    Divider()

                    Text(product.description)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("product_description")

                    Button {
                        appState.addToCart(product)
                        addedToCart = true
                    } label: {
                        Label(
                            addedToCart ? "Added to Cart" : "Add to Cart",
                            systemImage: addedToCart ? "checkmark.circle.fill" : "cart.badge.plus"
                        )
                        .frame(maxWidth: .infinity)
                        .padding()
                        .background(addedToCart ? Color.green : Color.blue)
                        .foregroundStyle(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                        .font(.headline)
                    }
                    .accessibilityIdentifier("add_to_cart_button")
                    .padding(.top, 8)
                }
                .padding(20)
            }
        }
        .navigationTitle(product.name)
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .toolbar {
            ToolbarItem(placement: .navigationBarLeading) {
                Button {
                    dismiss()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "chevron.left")
                        Text("Products")
                    }
                }
                .accessibilityIdentifier("back_button")
                .accessibilityLabel("Products")
            }
        }
    }
}

#Preview {
    NavigationStack {
        ProductDetailView(product: Product.catalog[0])
            .environment(AppState())
    }
}
