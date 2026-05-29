import SwiftUI

struct ProductListView: View {
    @State private var searchText = ""

    var filteredProducts: [Product] {
        guard !searchText.isEmpty else { return Product.catalog }
        return Product.catalog.filter {
            $0.name.localizedCaseInsensitiveContains(searchText) ||
            $0.category.localizedCaseInsensitiveContains(searchText)
        }
    }

    var body: some View {
        NavigationStack {
            List(filteredProducts) { product in
                NavigationLink {
                    ProductDetailView(product: product)
                } label: {
                    ProductRowView(product: product)
                }
                .accessibilityIdentifier("product_\(product.id)")
            }
            .accessibilityIdentifier("product_list")
            .searchable(text: $searchText, prompt: "Search products")
            .navigationTitle("Products")
        }
    }
}

private struct ProductRowView: View {
    let product: Product

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: product.symbolName)
                .font(.title2)
                .frame(width: 44, height: 44)
                .background(.blue.opacity(0.1))
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .foregroundStyle(.blue)

            VStack(alignment: .leading, spacing: 2) {
                Text(product.name)
                    .font(.headline)
                Text(product.category)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Text(product.price, format: .currency(code: "USD"))
                .font(.subheadline.bold())
        }
        .padding(.vertical, 4)
    }
}

#Preview {
    ProductListView()
        .environment(AppState())
}
