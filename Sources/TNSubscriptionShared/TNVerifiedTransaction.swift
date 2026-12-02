import Foundation
import StoreKit

// MARK: - TNVerifiedTransaction

/// A transaction Apple's signature check passed on the device, with the signed JWS your server
/// needs to verify it again on its side.
/// (Một giao dịch đã qua kiểm tra chữ ký của Apple trên thiết bị, kèm chuỗi JWS đã ký mà server của
/// bạn cần để tự xác minh lại.)
///
/// Send `jwsRepresentation` to your server and verify it there with Apple's App Store Server
/// Library, or look the transaction up by `id` with the App Store Server API. Deduplicate on
/// `id`: the same transaction can be delivered more than once (a retry after your server failed,
/// or a relaunch before it was finished).
/// (Gửi `jwsRepresentation` lên server và xác minh bằng App Store Server Library của Apple, hoặc tra
/// giao dịch theo `id` qua App Store Server API. Hãy chống trùng theo `id`: một giao dịch có thể được
/// gửi nhiều lần — thử lại sau khi server lỗi, hoặc mở lại app trước khi nó được hoàn tất.)
public struct TNVerifiedTransaction: Sendable {

    /// Where the transaction came from. (Giao dịch đến từ đâu.)
    public enum Source: String, Sendable {
        /// A purchase made through this package, in this session. (Giao dịch mua qua package, trong phiên này.)
        case purchase
        /// `Transaction.updates`: a renewal, an Ask to Buy approval, an offer code, a refund, or a
        /// purchase from another device. (Gia hạn, Ask to Buy được duyệt, offer code, hoàn tiền,
        /// hoặc giao dịch từ máy khác.)
        case update
        /// Left unfinished by an earlier run — including one your handler failed — and delivered
        /// again. (Còn dở từ lần chạy trước — kể cả lần handler của bạn lỗi — và được gửi lại.)
        case unfinished
    }

    /// The decoded transaction. (Giao dịch đã giải mã.)
    public let transaction: StoreKit.Transaction

    /// The transaction exactly as Apple signed it (a JWS). This is what your server verifies.
    /// (Giao dịch đúng như Apple đã ký — một JWS. Đây là thứ server của bạn xác minh.)
    public let jwsRepresentation: String

    /// Where the transaction came from. (Giao dịch đến từ đâu.)
    public let source: Source

    public init(transaction: StoreKit.Transaction, jwsRepresentation: String, source: Source) {
        self.transaction = transaction
        self.jwsRepresentation = jwsRepresentation
        self.source = source
    }

    /// Unwraps a StoreKit result, or `nil` when Apple's signature check failed.
    /// (Mở một kết quả StoreKit, hoặc `nil` khi kiểm tra chữ ký của Apple thất bại.)
    package init?(_ result: VerificationResult<StoreKit.Transaction>, source: Source) {
        guard case .verified(let transaction) = result else { return nil }
        self.init(transaction: transaction, jwsRepresentation: result.jwsRepresentation, source: source)
    }

    /// The transaction ID — the key to deduplicate on. (ID giao dịch — khoá để chống trùng.)
    public var id: UInt64 { transaction.id }
    /// The first transaction of this subscription. (Giao dịch đầu tiên của subscription này.)
    public var originalID: UInt64 { transaction.originalID }
    /// The product bought. (Sản phẩm đã mua.)
    public var productID: String { transaction.productID }
    /// The token attached at purchase — your account ID if you set one. (Token gắn lúc mua — ID tài
    /// khoản của bạn nếu đã đặt.)
    public var appAccountToken: UUID? { transaction.appAccountToken }
}
