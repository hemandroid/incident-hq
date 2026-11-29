import Foundation

struct Product: Identifiable {
    let id: Int
    let name: String
    let price: Double
}

struct Session {
    let token: String
}

struct Review {
    let stars: Int
}

enum CouponError: Error {
    case serviceUnavailable(status: Int)
}

enum Products {
    static let all = [
        Product(id: 1, name: "Cirrus Hoodie", price: 59),
        Product(id: 2, name: "Stratus Jacket", price: 129),
        Product(id: 3, name: "Cumulus Beanie", price: 24),
        Product(id: 4, name: "Nimbus Backpack", price: 89),
    ]
}
