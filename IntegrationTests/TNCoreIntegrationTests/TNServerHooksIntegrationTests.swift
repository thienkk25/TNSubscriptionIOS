import XCTest
import StoreKit
import StoreKitTest
@testable import TNSubscriptionCore
@testable import TNSubscriptionShared

/// The hooks for apps with their own server: server-granted entitlements, the transaction
/// handler, a custom `appAccountToken`, and server-verified consumable crediting.
/// (Các hook cho app có server riêng: quyền lợi do server cấp, transaction handler,
/// `appAccountToken` riêng, và cộng consumable qua server.)
///
/// What matters most: a server failure never costs the user access or money, and nothing is
/// credited twice.
/// (Điều quan trọng nhất: server lỗi không bao giờ làm user mất quyền hay mất tiền, và không gì bị
/// cộng hai lần.)
@MainActor
final class TNServerHooksIntegrationTests: TNCoreIntegrationTestCase {

    private struct ServerDown: Error {}

    override func tearDown() async throws {
        TNIdentity.setAppAccountToken(nil)
        try await super.tearDown()
    }

    private func unfinishedIDs() async -> Set<UInt64> {
        var ids: Set<UInt64> = []
        for await result in StoreKit.Transaction.unfinished {
            if case .verified(let transaction) = result { ids.insert(transaction.id) }
        }
        return ids
    }

    // MARK: - Transaction Handler

    func testTheHandlerGetsThePurchaseWithItsJWSBeforeItIsFinished() async throws {
        let core = await makeCore()
        var received: [TNVerifiedTransaction] = []
        core.configureTransactionHandler { received.append($0) }

        try await purchase(TestProduct.yearly, with: core)

        let delivered = try XCTUnwrap(received.first { $0.source == .purchase })
        XCTAssertEqual(delivered.productID, TestProduct.yearly)
        XCTAssertEqual(delivered.jwsRepresentation.split(separator: ".").count, 3, "A JWS has three dot-separated parts.")
        // StoreKitTest drops a finish() made right after purchase() once an earlier SKTestSession
        // ran in the process (traced: Core calls it, and the same call a moment later sticks).
        // A dropped finish only means StoreKit hands the transaction back, so check the outcome
        // after the pending pass that runs at launch.
        // (StoreKitTest bỏ qua finish() gọi ngay sau purchase() khi trong process đã có một
        // SKTestSession trước đó — đã kiểm tra: Core có gọi, và gọi lại một lúc sau thì ăn. finish bị
        // bỏ chỉ khiến StoreKit trả lại giao dịch, nên kiểm tra kết quả sau lượt xử lý lúc mở app.)
        await core.retryPendingTransactions()
        let unfinished = await unfinishedIDs()
        XCTAssertFalse(unfinished.contains(delivered.id), "Taken by the server, so it is finished.")
        XCTAssertTrue(received.allSatisfy { $0.id == delivered.id }, "Only this purchase reached the server.")
    }

    func testAFailingServerKeepsAccessAndTheTransactionComesBack() async throws {
        let core = await makeCore()
        var serverUp = false
        var taken: [UInt64] = []
        core.configureTransactionHandler { transaction in
            guard serverUp else { throw ServerDown() }
            taken.append(transaction.id)
        }

        try await purchase(TestProduct.monthly, with: core)

        XCTAssertTrue(core.isPremium, "Apple verified the purchase; the server being down must not lock the user.")
        let pending = await unfinishedIDs()
        XCTAssertEqual(pending.count, 1, "Left unfinished so StoreKit hands it back.")

        serverUp = true
        await core.retryPendingTransactions()

        XCTAssertTrue(taken.contains(try XCTUnwrap(pending.first)))
        let afterRetry = await unfinishedIDs()
        XCTAssertTrue(afterRetry.isEmpty, "Finished once the server took it.")
    }

    // MARK: - Server Entitlements

    func testAServerGrantUnlocksWithoutAnyApplePurchase() async {
        let core = await makeCore()
        core.configureServerEntitlements {
            [TNServerEntitlement(id: "Premium", expirationDate: Date().addingTimeInterval(3600))]
        }
        await core.resolveEntitlement()

        XCTAssertTrue(core.isPremium)
        XCTAssertTrue(core.hasEntitlement("Premium"))
        XCTAssertEqual(core.serverGrantedEntitlements, ["Premium"])
        XCTAssertNil(core.entitlementInfo(for: "Premium"), "A server grant has no Apple transaction to describe.")
    }

    func testAnExpiredServerGrantUnlocksNothing() async {
        let core = await makeCore()
        core.configureServerEntitlements {
            [TNServerEntitlement(id: "Premium", expirationDate: Date().addingTimeInterval(-60))]
        }
        await core.resolveEntitlement()

        XCTAssertFalse(core.isPremium)
        XCTAssertEqual(core.entitlementState, .locked)
    }

    func testAnOutageKeepsTheServersLastAnswer() async {
        let core = await makeCore()
        var serverUp = true
        core.configureServerEntitlements {
            guard serverUp else { throw ServerDown() }
            return [TNServerEntitlement(id: "Premium")]
        }
        await core.resolveEntitlement()
        XCTAssertTrue(core.isPremium)

        serverUp = false
        await core.resolveEntitlement()

        XCTAssertTrue(core.isPremium, "Offline must not lock a web subscriber.")
        XCTAssertEqual(core.serverGrantedEntitlements, ["Premium"])
    }

    func testServerGrantsAddToApplesAndNeverRemoveThem() async throws {
        let core = await makeCore()
        core.configureServerEntitlements { [] }
        try await purchase(TestProduct.yearly, with: core)

        XCTAssertTrue(core.hasEntitlement("Premium"), "An empty server answer cannot revoke an Apple purchase.")
        XCTAssertTrue(core.serverGrantedEntitlements.isEmpty)
    }

    func testAServerGrantSurvivesARelaunchInTheWarmStartCache() async {
        let core = await makeCore()
        core.configureServerEntitlements { [TNServerEntitlement(id: "Premium")] }
        await core.resolveEntitlement()

        TNSubscriptionCore.resetForTesting(preserveCache: true)
        TNSubscriptionCore.configure(config: TNSubscriptionConfig(
            entitlements: [TNEntitlement(id: "Premium", productIDs: TestProduct.premiumProducts)]
        ))

        XCTAssertTrue(TNSubscriptionCore.shared.isPremium, "Unlocked at launch, before any await, so no paywall flash.")
    }

    // MARK: - appAccountToken

    func testACustomAppAccountTokenIsOnThePurchase() async throws {
        let account = UUID()
        TNIdentity.setAppAccountToken(account)
        // attachAppAccountToken is off by default: setting a token is the opt-in.
        let core = await makeCore()

        try await purchase(TestProduct.weekly, with: core)

        let transaction = try XCTUnwrap(core.entitlementInfo(for: "Premium")?.transaction)
        XCTAssertEqual(transaction.appAccountToken, account)
    }

    func testWithoutATokenNothingIsAttachedByDefault() async throws {
        let core = await makeCore()

        try await purchase(TestProduct.weekly, with: core)

        XCTAssertNil(core.entitlementInfo(for: "Premium")?.transaction.appAccountToken)
    }

    // MARK: - Consumable Credit Handler

    private let coinPack = TNConsumableProduct(id: TestProduct.coins, reward: 100, currency: "coins")

    private func makeConsumables() async -> TNConsumableManager {
        TNConsumableManager.configure(products: [coinPack])
        let manager = TNConsumableManager.shared!
        await manager.loadProductsAsync()
        return manager
    }

    func testTheServersBalanceIsTheOneShown() async throws {
        let manager = await makeConsumables()
        var credits: [TNConsumableCredit] = []
        manager.configureCreditHandler { credit in
            credits.append(credit)
            return 999
        }

        try await manager.purchaseAsync(productId: TestProduct.coins)

        XCTAssertEqual(manager.balance(for: "coins"), 999, "The server is authoritative.")
        XCTAssertEqual(credits.count, 1)
        XCTAssertEqual(credits.first?.product.reward, 100)
        XCTAssertFalse(credits.first?.transaction.jwsRepresentation.isEmpty ?? true)
    }

    func testTheCustomTokenTellsTheServerWhoseCoinsTheyAre() async throws {
        let account = UUID()
        TNIdentity.setAppAccountToken(account)
        let manager = await makeConsumables()
        var token: UUID?
        manager.configureCreditHandler { credit in
            token = credit.transaction.appAccountToken
            return nil
        }

        try await manager.purchaseAsync(productId: TestProduct.coins)

        XCTAssertEqual(token, account)
    }

    func testANilAnswerCreditsTheRewardLocally() async throws {
        let manager = await makeConsumables()
        manager.configureCreditHandler { _ in nil }

        try await manager.purchaseAsync(productId: TestProduct.coins)

        XCTAssertEqual(manager.balance(for: "coins"), 100)
    }

    func testAFailedCreditIsNeverLostAndIsCreditedOnce() async throws {
        let manager = await makeConsumables()
        var serverUp = false
        var successfulCredits = 0
        manager.configureCreditHandler { _ in
            guard serverUp else { throw ServerDown() }
            successfulCredits += 1
            return nil
        }

        do {
            try await manager.purchaseAsync(productId: TestProduct.coins)
            XCTFail("A purchase the server did not credit must say so.")
        } catch TNConsumableManager.ConsumableError.creditDelayed {
            // expected (đúng như mong đợi)
        }
        XCTAssertEqual(manager.balance(for: "coins"), 0, "Nothing is credited locally while the server has not.")

        serverUp = true
        await manager.retryPendingCredits()
        await manager.retryPendingCredits()

        XCTAssertEqual(manager.balance(for: "coins"), 100, "Paid once, credited once.")
        XCTAssertEqual(successfulCredits, 1)
    }
}
