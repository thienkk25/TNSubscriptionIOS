import Foundation

// MARK: - TNConsumableProduct

/// A consumable product and the reward it credits — the same type in every engine.
/// (Một sản phẩm consumable và phần thưởng nó cộng — cùng một kiểu ở mọi engine.)
///
/// ```swift
/// TNConsumableProduct(id: "com.app.100coins", reward: 100, currency: "coins")
/// ```
public struct TNConsumableProduct: Hashable, Sendable {
    /// The StoreKit product ID. (Product ID của StoreKit.)
    public let id: String

    /// How much of `currency` a purchase credits. (Số lượng `currency` mỗi lần mua được cộng.)
    public let reward: Int

    /// The currency bucket, e.g. `"coins"`. (Loại tiền, ví dụ `"coins"`.)
    public let currency: String

    public init(id: String, reward: Int, currency: String) {
        self.id = id
        self.reward = reward
        self.currency = currency
    }
}

// MARK: - TNConsumableCredit

/// A consumable purchase handed to your server to verify and credit — see
/// `TNConsumableManager.configureCreditHandler(_:)`.
/// (Một giao dịch consumable chuyển lên server để xác minh và cộng — xem
/// `TNConsumableManager.configureCreditHandler(_:)`.)
public struct TNConsumableCredit: Sendable {
    /// Your definition of the pack: reward and currency. (Định nghĩa gói của bạn: phần thưởng, loại tiền.)
    public let product: TNConsumableProduct
    /// The verified transaction and its JWS. Credit once per `transaction.id`.
    /// (Giao dịch đã xác minh kèm JWS. Chỉ cộng một lần cho mỗi `transaction.id`.)
    public let transaction: TNVerifiedTransaction

    public init(product: TNConsumableProduct, transaction: TNVerifiedTransaction) {
        self.product = product
        self.transaction = transaction
    }
}
