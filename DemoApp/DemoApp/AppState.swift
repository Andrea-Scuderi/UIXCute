import SwiftUI

@Observable
final class AppState {
    var isLoggedIn = false
    var username = ""
    var cartItems: [CartItem] = []

    struct CartItem: Identifiable {
        let id = UUID()
        let product: Product
        var quantity: Int
    }

    func addToCart(_ product: Product) {
        if let index = cartItems.firstIndex(where: { $0.product.id == product.id }) {
            cartItems[index].quantity += 1
        } else {
            cartItems.append(CartItem(product: product, quantity: 1))
        }
    }

    func removeFromCart(_ product: Product) {
        cartItems.removeAll { $0.product.id == product.id }
    }

    var cartTotal: Double {
        cartItems.reduce(0) { $0 + $1.product.price * Double($1.quantity) }
    }

    var cartCount: Int {
        cartItems.reduce(0) { $0 + $1.quantity }
    }
}
