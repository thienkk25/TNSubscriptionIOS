import Foundation

// MARK: - TNServerEntitlement

/// An entitlement your own server grants — a purchase made on Android or the web, a support
/// grant, a gift — which StoreKit cannot see.
/// (Một quyền lợi do server của bạn cấp — mua trên Android hay web, cấp tay khi hỗ trợ, quà tặng —
/// những thứ StoreKit không nhìn thấy.)
///
/// Return these from the provider passed to `configureServerEntitlements(_:)`.
/// (Trả về từ provider truyền vào `configureServerEntitlements(_:)`.)
public struct TNServerEntitlement: Hashable, Sendable {

    /// The entitlement ID, the same one as in your `TNEntitlement` list, e.g. `"Premium"`.
    /// (ID quyền lợi, giống trong danh sách `TNEntitlement`, ví dụ `"Premium"`.)
    public let id: String

    /// When the grant ends. `nil` means it does not expire.
    /// (Khi nào quyền lợi hết hạn. `nil` nghĩa là không hết hạn.)
    public let expirationDate: Date?

    public init(id: String, expirationDate: Date? = nil) {
        self.id = id
        self.expirationDate = expirationDate
    }

    /// `true` while the grant has not expired. (`true` khi quyền lợi chưa hết hạn.)
    public func isActive(at date: Date = Date()) -> Bool {
        expirationDate.map { $0 > date } ?? true
    }
}

/// Asks your server which entitlements it grants this user. Throw when the server cannot be
/// reached: the last answer is kept until it expires.
/// (Hỏi server của bạn đang cấp những quyền lợi nào cho user này. Hãy throw khi không gọi được
/// server: câu trả lời gần nhất được giữ lại cho tới khi hết hạn.)
public typealias TNServerEntitlementProvider = @MainActor () async throws -> [TNServerEntitlement]

/// Receives every verified subscription and lifetime transaction, with its JWS, before it is
/// finished. Throw to leave it unfinished, so it is delivered again later.
/// (Nhận mọi giao dịch subscription và mua vĩnh viễn đã xác minh, kèm JWS, trước khi nó được hoàn
/// tất. Throw để để nó dở dang, nó sẽ được gửi lại sau.)
public typealias TNTransactionHandler = @MainActor (TNVerifiedTransaction) async throws -> Void

// MARK: - Merge Rules

/// How server grants combine with StoreKit's. Pure, so it is tested without a server.
/// (Cách quyền lợi từ server gộp với quyền lợi từ StoreKit. Thuần tuý, nên test được mà không cần server.)
enum TNServerGrantRules {

    /// The unexpired grants, one per ID, keeping the longest-lasting.
    /// (Các quyền lợi chưa hết hạn, mỗi ID một bản, giữ bản kéo dài nhất.)
    static func activeExpiries(_ grants: [TNServerEntitlement], now: Date) -> [String: Date?] {
        var result: [String: Date?] = [:]
        for grant in grants where grant.isActive(at: now) {
            if let existing = result[grant.id],
               !TNStoreKitGrants.lastsLonger(grant.expirationDate, than: existing) {
                continue
            }
            result[grant.id] = grant.expirationDate
        }
        return result
    }

    /// Two expiry maps merged, keeping the later expiry for an ID present in both.
    /// (Gộp hai bảng hạn, giữ hạn muộn hơn cho ID có ở cả hai.)
    static func merge(_ lhs: [String: Date?], _ rhs: [String: Date?]) -> [String: Date?] {
        lhs.merging(rhs) { first, second in
            TNStoreKitGrants.lastsLonger(second, than: first) ? second : first
        }
    }
}
