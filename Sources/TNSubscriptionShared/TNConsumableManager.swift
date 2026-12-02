import Foundation
import StoreKit
import Combine

// `TNConsumableProduct` lives in TNSubscriptionShared. (`TNConsumableProduct` nằm trong TNSubscriptionShared.)

// MARK: - Storage Keys

// These are deliberately the SAME keys in every engine, the RevenueCat one (`TNSubscriptionIOS`)
// included. Switching billing vendor must never cost a user the coins they bought, and the dedup
// list is shared for the same reason: a transaction credited before the switch must not be
// credited again after it.
// (Đây cố ý là CÙNG key ở mọi engine, kể cả engine RevenueCat (`TNSubscriptionIOS`). Đổi nhà cung
// cấp không bao giờ được làm người dùng mất coin đã mua, và danh sách chống trùng dùng chung cũng vì
// thế: giao dịch đã cộng trước khi đổi thì không được cộng lại sau khi đổi.)
private let tnBalanceKeyPrefix = "tn_consumable_balance_"
private let tnProcessedTxListKey = "tn_consumable_processed_tx_ids"
private let tnMaxProcessedTxHistory = 200

/// The keys `TNSubscriptionCore` used up to 1.3.x, read as a migration source only.
/// (Các key mà `TNSubscriptionCore` dùng tới bản 1.3.x, chỉ đọc để migrate.)
private let tnLegacyCoreBalanceKeyPrefix = "tn_core_consumable_balance_"
private let tnLegacyCoreProcessedTxListKey = "tn_core_consumable_processed_tx_ids"
/// Per-transaction flags from the earliest RevenueCat-engine builds, read once and folded into the list.
/// (Cờ theo từng giao dịch từ các bản đầu của engine RevenueCat, đọc một lần rồi gộp vào danh sách.)
private let tnLegacyTxFlagPrefix = "tn_consumable_tx_"

// MARK: - TNConsumableManager

/// Manages consumable in-app purchases and the balances they credit, on StoreKit 2 alone.
/// (Quản lý mua consumable và số dư tương ứng, chỉ dùng StoreKit 2.)
///
/// ### Where the balance lives (Số dư được lưu ở đâu)
/// On the device: the Keychain, mirrored to UserDefaults. There is no vendor backend keeping
/// a server-authoritative balance, which has two consequences worth being explicit about:
/// (Trên thiết bị: Keychain, có bản sao ở UserDefaults. Không có backend nào giữ số dư
/// "chuẩn" phía server, điều này dẫn tới hai hệ quả cần nói rõ:)
///
/// - The balance does **not** follow the user to a new device, and is lost if they delete the
///   app and the Keychain item with it. Purchases themselves are never lost — but a consumable
///   that was already credited cannot be re-credited by Apple, so plan for this.
///   (Số dư **không** theo người dùng sang máy mới, và sẽ mất nếu họ xoá app cùng Keychain item.
///   Bản thân giao dịch thì không bao giờ mất — nhưng một consumable đã được cộng thì Apple
///   không cộng lại, nên hãy tính trước việc này.)
/// - A determined user on a jailbroken device can edit it. For anything that must be
///   tamper-proof — a tradeable currency, anything that touches other players — keep the
///   authoritative balance on your own server and use `configureSpendHandler(_:)`.
///   (Người dùng trên máy jailbreak có thể sửa số dư. Với bất cứ thứ gì cần chống gian lận —
///   tiền có thể giao dịch, thứ ảnh hưởng tới người chơi khác — hãy giữ số dư chuẩn trên
///   server của bạn và dùng `configureSpendHandler(_:)`.)
///
/// ```swift
/// // 1. Configure (Cấu hình)
/// TNConsumableManager.configure(products: [
///     TNConsumableProduct(id: "com.app.100coins", reward: 100, currency: "coins"),
///     TNConsumableProduct(id: "com.app.500coins", reward: 500, currency: "coins"),
/// ])
///
/// // 2. Load products (Tải sản phẩm)
/// TNConsumableManager.shared.loadProducts()
///
/// // 3. Purchase (Mua)
/// let reward = try await TNConsumableManager.shared.purchaseAsync(productId: "com.app.100coins")
///
/// // 4. Read and spend (Đọc và tiêu)
/// let coins = TNConsumableManager.shared.balance(for: "coins")
/// TNConsumableManager.shared.deductBalance(10, for: "coins")
/// ```
///
/// ### Isolation (Cô lập luồng)
/// Everything that changes state — purchasing, loading, crediting, spending — is `@MainActor`.
/// Reads (`balance(for:)`, `canAfford`, the product lookups) are not, so existing call sites in any
/// engine keep compiling. This one class serves all four engines.
/// (Mọi thao tác thay đổi trạng thái — mua, tải, cộng, tiêu — là `@MainActor`. Các thao tác đọc
/// (`balance(for:)`, `canAfford`, tra sản phẩm) thì không, để code đang có ở mọi engine vẫn compile.
/// Một class này phục vụ cả bốn engine.)
public final class TNConsumableManager: ObservableObject {

    // MARK: - Singleton

    /// The shared instance. Only available after `configure(products:)` is called.
    /// (Instance dùng chung. Chỉ có sau khi gọi `configure(products:)`.)
    public private(set) static var shared: TNConsumableManager!

    /// `true` once `configure(products:)` has run.
    /// (`true` sau khi `configure(products:)` đã chạy.)
    public static var isConfigured: Bool { shared != nil }

    // MARK: - Published State

    /// StoreKit products loaded from the App Store, cheapest first.
    /// (Sản phẩm StoreKit đã tải từ App Store, rẻ nhất trước.)
    @Published public var storeProducts: [Product] = []

    /// `true` while products are loading.
    /// (`true` trong lúc đang tải sản phẩm.)
    @Published public var isLoadingProducts = false

    /// `true` while a purchase is in flight.
    /// (`true` trong lúc một giao dịch đang diễn ra.)
    @Published public var isPurchasing = false

    /// Current balances, keyed by currency name.
    /// (Số dư hiện tại, theo tên loại tiền.)
    @Published public var balances: [String: Int] = [:]

    /// Why the last product load failed, or `nil` on success.
    /// (Lý do lần tải sản phẩm gần nhất thất bại, hoặc `nil` nếu thành công.)
    @Published public var loadError: String?

    // MARK: - Internal

    private let products: [TNConsumableProduct]
    private var updatesTask: Task<Void, Never>?
    private var spendHandler: SpendHandler?
    private var creditHandler: CreditHandler?
    /// Transactions being credited right now. The credit handler is awaited between "already
    /// credited?" and "mark credited", so without this a retry racing `Transaction.updates` could
    /// credit one purchase twice.
    /// (Các giao dịch đang được cộng. Credit handler được `await` giữa bước "đã cộng chưa?" và "đánh
    /// dấu đã cộng", nên nếu thiếu tập này, một lần thử lại chạy song song với `Transaction.updates`
    /// có thể cộng một giao dịch hai lần.)
    private var creditingIDs: Set<UInt64> = []


    // MARK: - Configure

    /// Configures the consumable manager. Call once at launch.
    /// (Cấu hình consumable manager. Gọi một lần khi khởi động.)
    public static func configure(products: [TNConsumableProduct]) {
        guard shared == nil else {
            TNLog.warn("[Consumable] configure(products:) was called more than once; the later call was ignored.")
            return
        }

        if products.isEmpty {
            TNLog.warn("[Consumable] configure(products:) was passed an empty list; nothing can be purchased.")
        }
        for product in products where product.reward <= 0 {
            TNLog.error("[Consumable] '\(product.id)' has a reward of \(product.reward); buying it would credit nothing.")
        }
        let duplicates = Dictionary(grouping: products, by: \.id).filter { $1.count > 1 }.keys
        if !duplicates.isEmpty {
            TNLog.error("[Consumable] Duplicate product IDs \(duplicates.sorted()); only the first of each is reachable.")
        }

        shared = TNConsumableManager(products: products)
        TNLog.info("[Consumable] Configured with \(products.count) product(s): \(products.map(\.id)).")
    }

    /// Tears down the configured instance, its balances and its dedup history.
    /// (Phá bỏ instance đã cấu hình, số dư và lịch sử chống trùng của nó.)
    ///
    /// **Test-only**, for the same reason as the engines' `resetForTesting()`.
    /// Balances persist in the Keychain, so without this a crediting test would see the
    /// previous test's coins and the dedup list would suppress a legitimate credit.
    /// (**Chỉ dùng cho test**, vì cùng lý do như `resetForTesting()` của các engine.
    /// Số dư lưu trong Keychain, nên nếu không có hàm này, một test cộng thưởng sẽ thấy số coin
    /// của test trước và danh sách chống trùng sẽ chặn một lần cộng hợp lệ.)
    @MainActor
    internal static func resetForTesting(currencies: [String] = []) {
        resetInstanceForTesting()
        UserDefaults.standard.removeObject(forKey: tnProcessedTxListKey)
        UserDefaults.standard.removeObject(forKey: tnLegacyCoreProcessedTxListKey)
        for currency in currencies {
            let key = tnBalanceKeyPrefix + currency
            UserDefaults.standard.removeObject(forKey: key)
            TNIdentity.saveToKeychain(account: key, value: "0")
        }
    }

    /// Drops the singleton but keeps the persisted balances and dedup history.
    /// (Bỏ singleton nhưng giữ lại số dư đã lưu và lịch sử chống trùng.)
    ///
    /// **Test-only.** This is what an app relaunch actually looks like, so it is the only way
    /// to test that a balance survives one and that recovery does not re-credit.
    /// (**Chỉ dùng cho test.** Đây đúng là những gì xảy ra khi mở lại app, nên nó là cách duy
    /// nhất để kiểm tra số dư còn nguyên sau khi mở lại và recovery không cộng thưởng lần hai.)
    @MainActor
    internal static func resetInstanceForTesting() {
        shared?.updatesTask?.cancel()
        shared?.updatesTask = nil
        shared = nil
    }

    private init(products: [TNConsumableProduct]) {
        self.products = products

        // Restore balances: the Keychain is the source of truth, with a one-time
        // migration from a UserDefaults-only earlier build.
        for currency in Set(products.map(\.currency)) {
            let key = tnBalanceKeyPrefix + currency
            let coreKey = tnLegacyCoreBalanceKeyPrefix + currency
            if let stored = TNIdentity.loadFromKeychain(account: key), let value = Int(stored) {
                balances[currency] = max(0, value)
            } else if let stored = TNIdentity.loadFromKeychain(account: coreKey), let value = Int(stored) {
                // Written by TNSubscriptionCore 1.3.x or earlier: carry it over rather than zero it.
                let migrated = max(0, value)
                balances[currency] = migrated
                TNIdentity.saveToKeychain(account: key, value: "\(migrated)")
                TNLog.info("[Consumable] Migrated the '\(currency)' balance from the TNSubscriptionCore 1.3 key.")
            } else {
                let legacy = max(0, UserDefaults.standard.integer(forKey: key))
                balances[currency] = legacy
                if legacy > 0 {
                    TNIdentity.saveToKeychain(account: key, value: "\(legacy)")
                    TNLog.debug("[Consumable] Migrated the '\(currency)' balance into the Keychain.")
                }
            }
        }

        // 1. Credit anything left unfinished by a previous run: a crash or a dropped
        //    connection between the payment and the grant must not cost the user coins.
        Task { @MainActor [weak self] in
            await self?.recoverUnfinishedTransactions()
        }

        // 2. Watch for transactions arriving on their own — a pending Ask-to-Buy approval,
        //    or a purchase made on another device.
        updatesTask = Task { [weak self] in
            for await result in StoreKit.Transaction.updates {
                guard let verified = TNVerifiedTransaction(result, source: .update) else { continue }
                await self?.processLoggingFailure(verified)
            }
        }
    }

    deinit {
        updatesTask?.cancel()
    }

    // MARK: - Transaction Recovery

    private func isProcessed(_ transactionId: UInt64) -> Bool {
        let key = "\(transactionId)"
        let list = UserDefaults.standard.stringArray(forKey: tnProcessedTxListKey) ?? []
        if list.contains(key) { return true }
        if UserDefaults.standard.bool(forKey: tnLegacyTxFlagPrefix + key) {
            UserDefaults.standard.removeObject(forKey: tnLegacyTxFlagPrefix + key)
            markProcessed(transactionId)
            return true
        }
        // A transaction TNSubscriptionCore 1.3.x credited under its old key is still credited.
        // (Giao dịch mà TNSubscriptionCore 1.3.x đã cộng dưới key cũ vẫn tính là đã cộng.)
        let legacy = UserDefaults.standard.stringArray(forKey: tnLegacyCoreProcessedTxListKey) ?? []
        return legacy.contains(key)
    }

    private func markProcessed(_ transactionId: UInt64) {
        let key = "\(transactionId)"
        var list = UserDefaults.standard.stringArray(forKey: tnProcessedTxListKey) ?? []
        guard !list.contains(key) else { return }
        list.append(key)
        // A bounded ring buffer: unbounded growth would eventually bloat the plist,
        // and a transaction 200 purchases ago can no longer be unfinished.
        if list.count > tnMaxProcessedTxHistory {
            list.removeFirst(list.count - tnMaxProcessedTxHistory)
        }
        UserDefaults.standard.set(list, forKey: tnProcessedTxListKey)
    }

    @MainActor
    private func recoverUnfinishedTransactions() async {
        for await result in StoreKit.Transaction.unfinished {
            guard let verified = TNVerifiedTransaction(result, source: .unfinished) else { continue }
            await processLoggingFailure(verified)
        }
        TNLog.debug("[Consumable] Unfinished transaction recovery complete.")
    }

    /// Credits a transaction exactly once, then finishes it.
    /// (Cộng tiền cho một giao dịch đúng một lần, rồi hoàn tất giao dịch.)
    ///
    /// The order matters: credit first, mark second, finish last. Finishing before the
    /// credit is persisted would lose the purchase if the app died in between.
    /// (Thứ tự rất quan trọng: cộng tiền trước, ghi dấu sau, hoàn tất cuối cùng. Nếu hoàn tất
    /// trước khi số dư được lưu, giao dịch sẽ mất nếu app tắt giữa hai bước.)
    @MainActor
    @discardableResult
    private func process(_ verified: TNVerifiedTransaction) async throws -> Bool {
        let transaction = verified.transaction
        guard let product = products.first(where: { $0.id == transaction.productID }) else {
            TNLog.verbose("[Consumable] Ignoring \(transaction.productID): not a configured consumable.")
            return false
        }

        if isProcessed(transaction.id) {
            TNLog.debug("[Consumable] Transaction \(transaction.id) for \(transaction.productID) was already credited; finishing it only.")
            await transaction.finish()
            return false
        }

        if transaction.revocationDate != nil {
            TNLog.warn("[Consumable] Transaction \(transaction.id) for \(transaction.productID) was refunded; not crediting.")
            markProcessed(transaction.id)
            await transaction.finish()
            return false
        }

        guard creditingIDs.insert(transaction.id).inserted else {
            TNLog.debug("[Consumable] Transaction \(transaction.id) is already being credited; skipping the duplicate.")
            return false
        }
        defer { creditingIDs.remove(transaction.id) }

        if let creditHandler {
            // Throwing leaves the transaction unmarked and unfinished, so StoreKit keeps it and it
            // is credited on the next try — the payment is never lost.
            let serverBalance = try await creditHandler(TNConsumableCredit(product: product, transaction: verified))
            if let serverBalance {
                setBalance(serverBalance, for: product.currency)
            } else {
                addBalance(product.reward, for: product.currency)
            }
        } else {
            addBalance(product.reward, for: product.currency)
        }
        markProcessed(transaction.id)
        await transaction.finish()

        TNLog.info("[Consumable] Credited transaction \(transaction.id): +\(product.reward) \(product.currency) for \(product.id).")
        return true
    }

    /// `process`, for the paths with no caller to report to: a failure is logged and the
    /// transaction waits for the next try.
    /// (`process` cho các luồng không có ai để báo lỗi: lỗi được ghi log và giao dịch chờ lần thử sau.)
    @MainActor
    private func processLoggingFailure(_ verified: TNVerifiedTransaction) async {
        do {
            try await process(verified)
        } catch {
            TNLog.warn("[Consumable] Your server did not credit transaction \(verified.id) for \(verified.productID) (\(error.localizedDescription)); it will be retried.")
        }
    }

    // MARK: - Load Products

    /// Fire-and-forget variant of `loadProductsAsync()`.
    /// (Phiên bản "gọi rồi quên" của `loadProductsAsync()`.)
    public func loadProducts() {
        Task { @MainActor in await loadProductsAsync() }
    }

    /// Fetches the configured consumables from the App Store.
    /// (Lấy các consumable đã cấu hình từ App Store.)
    @MainActor
    public func loadProductsAsync() async {
        isLoadingProducts = true
        loadError = nil
        defer { isLoadingProducts = false }

        let productIDs = Set(products.map(\.id))
        guard !productIDs.isEmpty else {
            loadError = NSLocalizedString("No products available.", comment: "")
            return
        }

        do {
            let fetched = try await Product.products(for: productIDs)
            storeProducts = fetched.sorted { $0.price < $1.price }

            if storeProducts.isEmpty {
                loadError = NSLocalizedString("No products available.", comment: "")
                TNLog.error("""
                [Consumable] The App Store returned 0 products for \(productIDs.sorted()). StoreKit needs either a \
                .storekit configuration file attached to the running scheme, or these product IDs live on App Store \
                Connect and the app runs on a real device signed in to a Sandbox Apple ID. A bare Simulator with no \
                StoreKit configuration returns nothing.
                """)
            } else {
                let missing = productIDs.subtracting(storeProducts.map(\.id))
                if !missing.isEmpty {
                    TNLog.warn("[Consumable] The App Store did not return \(missing.sorted()); those packs cannot be purchased.")
                }
                TNLog.info("[Consumable] Loaded \(storeProducts.count) product(s): \(storeProducts.map(\.id)).")
            }
        } catch {
            loadError = error.localizedDescription
            storeProducts = []
            TNLog.error("[Consumable] Loading products FAILED: \(error.localizedDescription)")
        }
    }

    // MARK: - Purchase

    /// Buys a consumable by product ID and returns the reward credited.
    /// (Mua một consumable theo product ID và trả về số lượng đã cộng.)
    @MainActor
    @discardableResult
    public func purchaseAsync(productId: String) async throws -> Int {
        guard let consumable = products.first(where: { $0.id == productId }) else {
            TNLog.error("[Consumable] '\(productId)' was never passed to configure(products:). Configured: \(products.map(\.id)).")
            throw ConsumableError.productNotConfigured(productId)
        }

        guard let storeProduct = storeProducts.first(where: { $0.id == productId }) else {
            TNLog.error("""
            [Consumable] '\(productId)' is configured but the App Store never returned it, so there is nothing to buy. \
            Call loadProducts() first, then check the product exists in the .storekit configuration file attached to \
            the scheme, or on App Store Connect. Loaded so far: \(storeProducts.map(\.id)). \
            Last load error: \(loadError ?? "none").
            """)
            throw ConsumableError.productNotLoaded(productId)
        }

        isPurchasing = true
        defer { isPurchasing = false }

        TNLog.info("[Consumable] Purchasing \(productId)…")

        let result: Product.PurchaseResult
        do {
            // Your user ID, when you set one, so your server can tell whose coins these are.
            // (ID user của bạn, nếu đã đặt, để server biết coin này của ai.)
            var options: Set<Product.PurchaseOption> = []
            if let token = TNIdentity.customAppAccountToken {
                options.insert(.appAccountToken(token))
            }
            result = try await storeProduct.purchase(options: options)
        } catch {
            TNLog.error("[Consumable] Purchase of \(productId) FAILED: \(error.localizedDescription)")
            throw error
        }

        switch result {
        case .success(let verification):
            guard let verified = TNVerifiedTransaction(verification, source: .purchase) else {
                TNLog.error("[Consumable] Purchase of \(productId) returned an UNVERIFIED transaction; no balance credited.")
                throw ConsumableError.verificationFailed
            }
            do {
                try await process(verified)
            } catch {
                TNLog.warn("[Consumable] Paid for \(productId), but your server did not credit it yet (\(error.localizedDescription)); it will be retried.")
                throw ConsumableError.creditDelayed(error)
            }
            return consumable.reward

        case .userCancelled:
            TNLog.info("[Consumable] Purchase of \(productId) cancelled by the user.")
            throw ConsumableError.userCancelled

        case .pending:
            TNLog.info("[Consumable] Purchase of \(productId) is pending approval (Ask to Buy); the balance is credited once approved.")
            throw ConsumableError.purchasePending

        @unknown default:
            TNLog.error("[Consumable] Purchase of \(productId) returned an unknown StoreKit result.")
            throw ConsumableError.unknown
        }
    }

    /// Buys a consumable by StoreKit `Product`.
    /// (Mua một consumable bằng `Product` của StoreKit.)
    @MainActor
    @discardableResult
    public func purchaseAsync(product: Product) async throws -> Int {
        try await purchaseAsync(productId: product.id)
    }

    /// Completion-handler variant, always called on the main actor.
    /// (Bản dùng completion handler, luôn gọi lại trên main actor.)
    public func purchase(productId: String, completion: @escaping (Result<Int, Error>) -> Void) {
        Task { @MainActor in
            do {
                completion(.success(try await purchaseAsync(productId: productId)))
            } catch {
                completion(.failure(error))
            }
        }
    }

    /// Completion-handler variant taking a StoreKit `Product`.
    /// (Bản dùng completion handler, nhận `Product` của StoreKit.)
    public func purchase(product: Product, completion: @escaping (Result<Int, Error>) -> Void) {
        purchase(productId: product.id, completion: completion)
    }

    // MARK: - Balances

    /// The current balance for a currency.
    /// (Số dư hiện tại của một loại tiền.)
    public func balance(for currency: String) -> Int {
        balances[currency] ?? 0
    }

    /// `true` when the balance covers `amount`.
    /// (`true` khi số dư đủ cho `amount`.)
    public func canAfford(_ amount: Int, currency: String) -> Bool {
        guard amount >= 0 else { return false }
        return balance(for: currency) >= amount
    }

    /// Credits a positive amount and persists it.
    /// (Cộng một số lượng dương và lưu lại.)
    @MainActor
    public func addBalance(_ amount: Int, for currency: String) {
        guard amount > 0 else { return }
        let current = balances[currency] ?? 0
        // Saturate instead of trapping: an overflow here would crash the app over a
        // number no real player reaches.
        let (sum, overflow) = current.addingReportingOverflow(amount)
        let newBalance = overflow ? Int.max : sum
        balances[currency] = newBalance
        persist(newBalance, for: currency)
        TNLog.debug("[Consumable] +\(amount) \(currency) → \(newBalance).")
    }

    /// Debits a positive amount. Returns `false` when the amount is invalid or the
    /// balance is insufficient — nothing is deducted in that case.
    /// (Trừ một số lượng dương. Trả về `false` khi số lượng không hợp lệ hoặc không đủ số dư —
    /// khi đó không trừ gì cả.)
    @MainActor
    @discardableResult
    public func deductBalance(_ amount: Int, for currency: String) -> Bool {
        guard amount > 0 else { return false }
        let current = balances[currency] ?? 0
        guard current >= amount else { return false }
        let newBalance = current - amount
        balances[currency] = newBalance
        persist(newBalance, for: currency)
        TNLog.debug("[Consumable] -\(amount) \(currency) → \(newBalance).")
        return true
    }

    /// Overwrites a balance — use when syncing from your own server.
    /// (Ghi đè số dư — dùng khi đồng bộ từ server của bạn.)
    @MainActor
    public func setBalance(_ amount: Int, for currency: String) {
        let clamped = max(0, amount)
        balances[currency] = clamped
        persist(clamped, for: currency)
        TNLog.debug("[Consumable] '\(currency)' set to \(clamped).")
    }

    private func persist(_ amount: Int, for currency: String) {
        let key = tnBalanceKeyPrefix + currency
        UserDefaults.standard.set(amount, forKey: key)
        TNIdentity.saveToKeychain(account: key, value: "\(amount)")
    }

    // MARK: - Server-Authoritative Spending

    /// Asks your backend to authorise a spend. Return `true` only when the server
    /// committed it.
    /// (Yêu cầu backend của bạn cho phép một lần tiêu. Chỉ trả về `true` khi server đã ghi nhận.)
    public typealias SpendHandler = @MainActor (_ currency: String, _ amount: Int, _ reference: String?) async throws -> Bool

    /// Routes `spendAsync` through your server instead of the local balance.
    /// (Chuyển `spendAsync` qua server của bạn thay vì số dư cục bộ.)
    ///
    /// Install this when the balance must be authoritative — anything tradeable, anything
    /// that affects other users, anything worth cheating for. Without it, `spendAsync`
    /// falls back to the local ledger, which is convenient but device-trusting.
    /// (Hãy gắn handler này khi số dư cần là chuẩn — thứ có thể giao dịch, thứ ảnh hưởng người
    /// khác, thứ đáng để gian lận. Nếu không gắn, `spendAsync` dùng sổ cục bộ: tiện, nhưng tin
    /// vào thiết bị.)
    @MainActor
    public func configureSpendHandler(_ handler: @escaping SpendHandler) {
        spendHandler = handler
        TNLog.info("[Consumable] A server-authoritative spend handler was installed.")
    }

    /// Spends from the balance: through your handler when one is installed, otherwise locally.
    /// (Tiêu từ số dư: qua handler của bạn nếu đã gắn, nếu không thì tiêu cục bộ.)
    ///
    /// - Parameter reference: An idempotency key or item ID your server can deduplicate on.
    ///   (Khoá idempotency hoặc ID vật phẩm để server của bạn chống trùng.)
    /// - Returns: `true` when the spend was committed.
    ///   (`true` khi đã trừ thành công.)
    @MainActor
    @discardableResult
    public func spendAsync(_ amount: Int, currency: String, reference: String? = nil) async throws -> Bool {
        guard amount > 0 else { return false }

        guard let spendHandler else {
            return deductBalance(amount, for: currency)
        }

        guard canAfford(amount, currency: currency) else {
            TNLog.debug("[Consumable] Local balance says \(currency) cannot cover \(amount); not calling the server.")
            return false
        }

        let committed = try await spendHandler(currency, amount, reference)
        if committed {
            // The server is authoritative, so mirror its decision locally rather than
            // deducting twice.
            _ = deductBalance(amount, for: currency)
            TNLog.info("[Consumable] Server committed a spend of \(amount) \(currency) (ref: \(reference ?? "none")).")
        } else {
            TNLog.warn("[Consumable] The server refused a spend of \(amount) \(currency) (ref: \(reference ?? "none")); the local balance is unchanged.")
        }
        return committed
    }

    // MARK: - Server-Verified Crediting (Cộng qua server)

    /// Asks your backend to verify a consumable purchase and credit it. Return the user's new
    /// balance for that currency as your server holds it, or `nil` to have the reward added to
    /// the local balance. Throw when it was not credited.
    /// (Yêu cầu backend xác minh một giao dịch consumable và cộng cho user. Trả về số dư mới của loại
    /// tiền đó theo server, hoặc `nil` để cộng phần thưởng vào số dư cục bộ. Throw khi chưa cộng được.)
    public typealias CreditHandler = @MainActor (_ credit: TNConsumableCredit) async throws -> Int?

    /// Routes every consumable purchase through your server before it is credited and finished —
    /// the counterpart of `configureSpendHandler(_:)` for the earning side.
    /// (Cho mọi giao dịch consumable đi qua server của bạn trước khi được cộng và hoàn tất — phần đối
    /// ứng của `configureSpendHandler(_:)` ở chiều cộng tiền.)
    ///
    /// Apple sends your server no notification when a consumable is bought, so this is the only
    /// way it learns of one. Verify `credit.transaction.jwsRepresentation`, credit the user once per
    /// `credit.transaction.id`, and return the new balance. When the handler throws, the purchase
    /// stays unfinished: `purchaseAsync` throws `.creditDelayed`, nothing is added locally, and the
    /// transaction is credited on the next launch or on `retryPendingCredits()` — the payment is
    /// never lost. Call it right after `configure(products:)`.
    /// (Apple không gửi thông báo nào cho server khi có người mua consumable, nên đây là cách duy nhất
    /// server biết. Xác minh `credit.transaction.jwsRepresentation`, cộng cho user đúng một lần theo
    /// `credit.transaction.id`, rồi trả về số dư mới. Khi handler throw, giao dịch được giữ dở dang:
    /// `purchaseAsync` throw `.creditDelayed`, không cộng gì cục bộ, và giao dịch được cộng ở lần mở app
    /// sau hoặc khi gọi `retryPendingCredits()` — tiền của user không bao giờ mất. Gọi ngay sau
    /// `configure(products:)`.)
    ///
    /// ```swift
    /// TNConsumableManager.shared.configureCreditHandler { credit in
    ///     try await api.creditPurchase(jws: credit.transaction.jwsRepresentation)  // returns the new balance
    /// }
    /// ```
    @MainActor
    public func configureCreditHandler(_ handler: @escaping CreditHandler) {
        creditHandler = handler
        TNLog.info("[Consumable] A server credit handler was installed.")
    }

    /// Credits every purchase your server has not taken yet, e.g. once the network is back.
    /// (Cộng mọi giao dịch server chưa nhận, ví dụ khi có mạng trở lại.)
    @MainActor
    public func retryPendingCredits() async {
        await recoverUnfinishedTransactions()
    }

    // MARK: - Helpers

    /// Every product passed to `configure(products:)`, in the order given.
    /// (Mọi sản phẩm đã truyền vào `configure(products:)`, theo đúng thứ tự.)
    ///
    /// These are your definitions (ID, reward, currency); `storeProducts` holds what the App Store
    /// returned for them (name, price). Use `consumableProduct(for:)` to go from one to the other.
    /// (Đây là định nghĩa của bạn — ID, phần thưởng, loại tiền; `storeProducts` là những gì App Store
    /// trả về cho chúng — tên, giá. Dùng `consumableProduct(for:)` để đi từ cái này sang cái kia.)
    public var configuredProducts: [TNConsumableProduct] { products }

    /// The configured currencies, each once, in the order they first appear.
    /// (Các loại tiền đã cấu hình, mỗi loại một lần, theo thứ tự xuất hiện đầu tiên.)
    public var currencies: [String] {
        var seen = Set<String>()
        return products.map(\.currency).filter { seen.insert($0).inserted }
    }

    /// The configured definition for a product ID.
    /// (Định nghĩa đã cấu hình của một product ID.)
    public func consumableProduct(for productId: String) -> TNConsumableProduct? {
        products.first { $0.id == productId }
    }

    /// Every configured product that credits a given currency.
    /// (Mọi sản phẩm đã cấu hình cộng vào một loại tiền.)
    public func products(for currency: String) -> [TNConsumableProduct] {
        products.filter { $0.currency == currency }
    }

    /// The loaded StoreKit product for a configured product ID.
    /// (Sản phẩm StoreKit đã tải, theo product ID đã cấu hình.)
    public func storeProduct(for productId: String) -> Product? {
        storeProducts.first { $0.id == productId }
    }

    // MARK: - Errors

    /// What can go wrong buying a consumable.
    /// (Các lỗi có thể xảy ra khi mua consumable.)
    public enum ConsumableError: LocalizedError {
        case productNotConfigured(String)
        case productNotLoaded(String)
        case verificationFailed
        case userCancelled
        case purchasePending
        /// Paid, but your credit handler has not credited it yet; it is retried automatically.
        /// (Đã thanh toán nhưng credit handler chưa cộng; sẽ tự thử lại.)
        case creditDelayed(Error)
        case unknown

        public var errorDescription: String? {
            switch self {
            case .productNotConfigured(let id):
                // (Sản phẩm '\(id)' chưa được cấu hình.)
                return "Product '\(id)' is not configured."
            case .productNotLoaded(let id):
                // (Sản phẩm '\(id)' chưa tải xong. Hãy gọi loadProducts() trước.)
                return "Product '\(id)' was not loaded from the App Store. Call loadProducts() first."
            case .verificationFailed:
                // (Xác minh giao dịch thất bại.)
                return NSLocalizedString("This purchase could not be verified with the App Store. Please contact support.", comment: "")
            case .userCancelled:
                // (Giao dịch đã bị huỷ.)
                return NSLocalizedString("Purchase was cancelled.", comment: "")
            case .purchasePending:
                // (Giao dịch đang chờ phê duyệt.)
                return NSLocalizedString("Your purchase is waiting for approval. You'll get access as soon as it's approved.", comment: "")
            case .creditDelayed:
                // (Đã thanh toán. Vật phẩm sẽ được cộng ngay khi kết nối lại được.)
                return NSLocalizedString("Your payment went through. The items will be added as soon as we can reach the server.", comment: "")
            case .unknown:
                // (Đã xảy ra lỗi không xác định.)
                return NSLocalizedString("Something went wrong with your purchase. Please try again.", comment: "")
            }
        }
    }
}
