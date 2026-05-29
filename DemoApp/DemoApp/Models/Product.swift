import Foundation

struct Product: Identifiable, Sendable {
    let id: Int
    let name: String
    let description: String
    let price: Double
    let symbolName: String
    let category: String
}

extension Product {
    static let catalog: [Product] = [
        Product(
            id: 1,
            name: "Wireless Headphones",
            description: "Premium noise-cancelling headphones with 30-hour battery life and studio-quality sound.",
            price: 79.99,
            symbolName: "headphones",
            category: "Audio"
        ),
        Product(
            id: 2,
            name: "Smart Watch",
            description: "Track fitness, receive notifications, and monitor your health with this advanced smartwatch.",
            price: 199.99,
            symbolName: "applewatch",
            category: "Wearables"
        ),
        Product(
            id: 3,
            name: "Bluetooth Speaker",
            description: "Compact, waterproof speaker with 360° sound and 12-hour playtime, perfect for outdoor use.",
            price: 49.99,
            symbolName: "hifispeaker.fill",
            category: "Audio"
        ),
        Product(
            id: 4,
            name: "Laptop Stand",
            description: "Adjustable aluminium stand for laptops up to 17 inches, with integrated cable management.",
            price: 35.99,
            symbolName: "laptopcomputer",
            category: "Accessories"
        ),
        Product(
            id: 5,
            name: "USB-C Hub",
            description: "7-in-1 hub with HDMI 4K, three USB-A ports, SD card reader, and 100 W PD charging.",
            price: 29.99,
            symbolName: "cable.connector",
            category: "Accessories"
        ),
        Product(
            id: 6,
            name: "Mechanical Keyboard",
            description: "Compact TKL layout with blue switches, RGB backlighting, and an aluminium top plate.",
            price: 89.99,
            symbolName: "keyboard",
            category: "Peripherals"
        ),
        Product(
            id: 7,
            name: "Portable Charger",
            description: "20 000 mAh power bank with dual USB-A and one USB-C port — charges three devices at once.",
            price: 39.99,
            symbolName: "battery.100.bolt",
            category: "Accessories"
        ),
        Product(
            id: 8,
            name: "Desk Lamp",
            description: "LED lamp with adjustable colour temperature, built-in USB charging port, and touch dimmer.",
            price: 44.99,
            symbolName: "lamp.desk.fill",
            category: "Accessories"
        ),
    ]
}
