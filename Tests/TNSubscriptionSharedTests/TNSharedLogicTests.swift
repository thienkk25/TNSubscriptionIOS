import XCTest
import StoreKit
@testable import TNSubscriptionShared

/// Tests for the logic every engine shares — run once, here, instead of once per engine.
/// (Test cho phần logic mọi engine dùng chung — chạy một lần ở đây thay vì mỗi engine một lần.)

// MARK: - Package Type

final class TNPackageTypeTests: XCTestCase {

    func testSortOrderPutsLongestCommitmentFirst() {
        let shuffled: [TNPackageType] = [.weekly, .lifetime, .monthly, .annual, .sixMonth]
        let sorted = shuffled.sorted { $0.sortOrder < $1.sortOrder }

        XCTAssertEqual(sorted, [.lifetime, .annual, .sixMonth, .monthly, .weekly])
    }

    func testEveryTypeHasADistinctSortOrder() {
        let orders = TNPackageType.allCases.map(\.sortOrder)
        XCTAssertEqual(Set(orders).count, orders.count, "Two package types share a sort order, so paywall ordering would be nondeterministic.")
    }

    func testOnlyCustomAndUnknownLackADisplayName() {
        for type in TNPackageType.allCases {
            switch type {
            case .custom, .unknown:
                XCTAssertNil(type.localizedName, "\(type) should fall back to the store's own product name.")
            default:
                XCTAssertNotNil(type.localizedName, "\(type) needs a display name for the paywall.")
            }
        }
    }
}

// MARK: - Entitlement Snapshot

final class TNEntitlementSnapshotTests: XCTestCase {

    func testSnapshotRoundTrips() {
        TNEntitlementSnapshot.shared.update(isPremium: true, active: ["Premium", "Sale"])

        XCTAssertTrue(TNEntitlementSnapshot.shared.isPremium)
        XCTAssertEqual(TNEntitlementSnapshot.shared.activeEntitlements, ["Premium", "Sale"])

        TNEntitlementSnapshot.shared.update(isPremium: false, active: [])

        XCTAssertFalse(TNEntitlementSnapshot.shared.isPremium)
        XCTAssertTrue(TNEntitlementSnapshot.shared.activeEntitlements.isEmpty)
    }

    func testConcurrentAccessDoesNotRace() {
        // The whole point of the snapshot is being readable off the main actor.
        // Run under the thread sanitiser to make this test meaningful.
        let iterations = 500
        let done = expectation(description: "concurrent access")
        done.expectedFulfillmentCount = iterations * 2

        for i in 0..<iterations {
            DispatchQueue.global().async {
                TNEntitlementSnapshot.shared.update(isPremium: i.isMultiple(of: 2), active: ["E\(i)"])
                done.fulfill()
            }
            DispatchQueue.global().async {
                _ = TNEntitlementSnapshot.shared.isPremium
                _ = TNEntitlementSnapshot.shared.activeEntitlements
                done.fulfill()
            }
        }

        wait(for: [done], timeout: 10)
    }
}

// MARK: - Identity

final class TNIdentityTests: XCTestCase {

    func testClientIdIsStableAcrossReads() {
        let first = TNIdentity.clientId
        let second = TNIdentity.clientId

        XCTAssertEqual(first, second)
        XCTAssertFalse(first.isEmpty)
    }

    func testClientIdIsAUUIDSoItCanBeUsedAsAnAppAccountToken() {
        // Apple rejects an appAccountToken that is not a UUID, which would fail the
        // purchase rather than just dropping the token.
        XCTAssertNotNil(UUID(uuidString: TNIdentity.clientId))
        XCTAssertNotNil(TNIdentity.appAccountToken)
    }

    func testIdentityHeadersIncludeUserIdOnlyWhenGiven() {
        let without = TNIdentity.identityHeaders()
        XCTAssertNotNil(without["X-Client-Id"])
        XCTAssertNotNil(without["X-Device-Id"])
        XCTAssertNil(without["X-User-Id"])

        let with = TNIdentity.identityHeaders(userId: "user-7")
        XCTAssertEqual(with["X-User-Id"], "user-7")

        let empty = TNIdentity.identityHeaders(userId: "")
        XCTAssertNil(empty["X-User-Id"], "An empty user ID should be omitted, not sent as a blank header.")
    }

    func testApplyingIdentityHeadersDoesNotMutateTheOriginal() {
        let original = URLRequest(url: URL(string: "https://example.com")!)
        let decorated = original.applyingTNIdentityHeaders()

        XCTAssertNil(original.value(forHTTPHeaderField: "X-Client-Id"))
        XCTAssertEqual(decorated.value(forHTTPHeaderField: "X-Client-Id"), TNIdentity.clientId)
    }
}

// MARK: - Custom appAccountToken

final class TNAppAccountTokenTests: XCTestCase {

    override func tearDown() {
        TNIdentity.setAppAccountToken(nil)
        super.tearDown()
    }

    func testWithoutACustomTokenTheClientIdIsUsed() {
        TNIdentity.setAppAccountToken(nil)
        XCTAssertNil(TNIdentity.customAppAccountToken)
        XCTAssertEqual(TNIdentity.appAccountToken, UUID(uuidString: TNIdentity.clientId))
    }

    func testACustomTokenWinsAndIsRemembered() {
        let account = UUID()
        TNIdentity.setAppAccountToken(account)
        XCTAssertEqual(TNIdentity.customAppAccountToken, account)
        XCTAssertEqual(TNIdentity.appAccountToken, account)
    }

    func testClearingGoesBackToTheClientId() {
        TNIdentity.setAppAccountToken(UUID())
        TNIdentity.setAppAccountToken(nil)
        XCTAssertEqual(TNIdentity.appAccountToken, UUID(uuidString: TNIdentity.clientId))
    }

    func testWhatIsAttachedToAPurchase() {
        TNIdentity.setAppAccountToken(nil)
        XCTAssertNil(TNIdentity.tokenToAttach(attachClientId: false), "Nothing is attached unless the app opts in.")
        XCTAssertEqual(TNIdentity.tokenToAttach(attachClientId: true), UUID(uuidString: TNIdentity.clientId))

        let account = UUID()
        TNIdentity.setAppAccountToken(account)
        XCTAssertEqual(TNIdentity.tokenToAttach(attachClientId: false), account, "Setting a token is the opt-in.")
        XCTAssertEqual(TNIdentity.tokenToAttach(attachClientId: true), account)
    }
}

// MARK: - Expiry Cache

final class TNEntitlementCacheExpiryTests: XCTestCase {

    private let key = "tn_test_expiry_cache"

    override func tearDown() {
        TNEntitlementCache.clear(key: key)
        super.tearDown()
    }

    func testExpiriesRoundTripAndLifetimeStaysNil() {
        let later = Date().addingTimeInterval(3600)
        TNEntitlementCache.store(["Pro": later, "Lifetime": nil, "Old": Date().addingTimeInterval(-60)], key: key)

        let read = TNEntitlementCache.unexpiredExpiries(key: key)

        XCTAssertEqual(Set(read.keys), ["Pro", "Lifetime"], "The expired entry is dropped.")
        XCTAssertEqual(read["Lifetime"] ?? Date(), nil, "A lifetime entry reads back as nil, not as distantFuture.")
        XCTAssertEqual((read["Pro"] ?? nil)?.timeIntervalSince1970 ?? 0, later.timeIntervalSince1970, accuracy: 0.001)
    }
}

// MARK: - Log Level

final class TNLogLevelTests: XCTestCase {

    func testLevelsAreOrderedBySeverity() {
        XCTAssertTrue(TNLogLevel.verbose < .debug)
        XCTAssertTrue(TNLogLevel.debug < .info)
        XCTAssertTrue(TNLogLevel.info < .warn)
        XCTAssertTrue(TNLogLevel.warn < .error)
        XCTAssertTrue(TNLogLevel.error < .none)
    }

    func testHandlerReceivesOnlyMessagesAtOrAboveTheThreshold() {
        let previousLevel = TNLog.level
        let previousHandler = TNLog.handler
        defer {
            TNLog.level = previousLevel
            TNLog.handler = previousHandler
        }

        var captured: [(TNLogLevel, String)] = []
        TNLog.handler = { captured.append(($0, $1)) }
        TNLog.level = .warn

        TNLog.verbose("v")
        TNLog.debug("d")
        TNLog.info("i")
        TNLog.warn("w")
        TNLog.error("e")

        XCTAssertEqual(captured.map(\.1), ["w", "e"])
    }

    func testNoneSilencesEverything() {
        let previousLevel = TNLog.level
        let previousHandler = TNLog.handler
        defer {
            TNLog.level = previousLevel
            TNLog.handler = previousHandler
        }

        var count = 0
        TNLog.handler = { _, _ in count += 1 }
        TNLog.level = .none

        TNLog.error("this must not be emitted")

        XCTAssertEqual(count, 0)
    }

    func testFilteredMessagesAreNeverEvaluated() {
        let previousLevel = TNLog.level
        let previousHandler = TNLog.handler
        defer {
            TNLog.level = previousLevel
            TNLog.handler = previousHandler
        }

        TNLog.handler = { _, _ in }
        TNLog.level = .error

        // String interpolation in a dropped log line must cost nothing: at .verbose this
        // package logs per transaction, and that adds up.
        var evaluated = false
        func expensive() -> String {
            evaluated = true
            return "expensive"
        }
        TNLog.debug(expensive())

        XCTAssertFalse(evaluated)
    }
}

// MARK: - Packages And Prices

final class TNPriceMathTests: XCTestCase {

    func testPackageTypeInference() {
        XCTAssertEqual(TNPackageType.inferred(unitDays: 7, value: 1), .weekly)
        XCTAssertEqual(TNPackageType.inferred(unitDays: 1, value: 7), .weekly)
        XCTAssertEqual(TNPackageType.inferred(unitDays: 30, value: 1), .monthly)
        XCTAssertEqual(TNPackageType.inferred(unitDays: 30, value: 3), .threeMonth)
        XCTAssertEqual(TNPackageType.inferred(unitDays: 30, value: 6), .sixMonth)
        XCTAssertEqual(TNPackageType.inferred(unitDays: 365, value: 1), .annual)
        XCTAssertEqual(TNPackageType.inferred(unitDays: 30, value: 12), .annual)
        XCTAssertEqual(TNPackageType.inferred(unitDays: 1, value: 10), .custom)
    }

    func testSavingsMathsOnTheWeeklyCaseThatOverflowedDecimal() {
        // $2/week ≈ $8.57/month vs $30/year = $2.50/month. In TNSubscriptionCore 1.1 this exact case
        // overflowed Decimal into nan and showed "SAVE 0%"; it must read 70.
        let weeklyPerMonth = Decimal(2) * Decimal(30) / Decimal(7)
        let yearlyPerMonth = Decimal(30) / Decimal(12)

        XCTAssertEqual(TNPriceMath.savingsPercentage(perMonth: yearlyPerMonth, comparedTo: weeklyPerMonth), 70)
    }

    func testSavingsIsNilWhenNotCheaper() {
        XCTAssertNil(TNPriceMath.savingsPercentage(perMonth: 5, comparedTo: 2))
        XCTAssertNil(TNPriceMath.savingsPercentage(perMonth: 5, comparedTo: 5))
        XCTAssertNil(TNPriceMath.savingsPercentage(perMonth: 1, comparedTo: 0))
    }

    func testSavingsRejectsNaNInsteadOfReportingZero() {
        XCTAssertNil(TNPriceMath.savingsPercentage(perMonth: .nan, comparedTo: 10),
                     "A nan must surface as 'no badge', never as 'SAVE 0%'.")
    }

    func testPeriodFormatting() {
        XCTAssertEqual(TNPeriodFormatter.string(unit: .day, count: 3), "3 Days")
        XCTAssertEqual(TNPeriodFormatter.string(unit: .week, count: 1), "1 Week")
        XCTAssertEqual(TNPeriodFormatter.string(unit: .month, count: 1), "1 Month")
        XCTAssertEqual(TNPeriodFormatter.string(unit: .year, count: 2), "2 Years")
        XCTAssertEqual(TNPeriodFormatter.string(unit: .month, count: 0), "1 Month", "A zero count is clamped, never rendered.")
    }
}

// MARK: - Recommended Plan

final class TNRecommendedPlanTests: XCTestCase {

    func testPicksTheCheapestPerMonth() {
        let prices: [String: Decimal] = ["weekly": 8, "yearly": 2.5, "monthly": 5]
        let picked = TNPriceMath.recommended(["weekly", "yearly", "monthly"]) { prices[$0] }
        XCTAssertEqual(picked, "yearly")
    }

    func testFallsBackToTheFirstWhenNothingHasAPeriod() {
        let picked = TNPriceMath.recommended(["lifetime", "other"]) { _ in nil }
        XCTAssertEqual(picked, "lifetime", "A paywall of lifetime-only plans still pre-selects one.")
    }

    func testIgnoresPlansWithoutAPeriod() {
        let prices: [String: Decimal] = ["monthly": 5]
        XCTAssertEqual(TNPriceMath.recommended(["lifetime", "monthly"]) { prices[$0] }, "monthly")
    }
}

// MARK: - Consumable Store Value Badges

final class TNConsumablePackValueTests: XCTestCase {

    private let packs = [
        TNPriceMath.PackPrice(id: "100", price: 0.99, reward: 100),    // 0.0099 / coin
        TNPriceMath.PackPrice(id: "500", price: 3.99, reward: 500),    // 0.00798 / coin
        TNPriceMath.PackPrice(id: "1500", price: 9.99, reward: 1500),  // 0.00666 / coin
    ]

    func testBonusIsMeasuredAgainstTheDearestUnitPrice() {
        let bonus = TNPriceMath.packBonus(packs)
        XCTAssertNil(bonus["100"], "The baseline pack has no bonus, so it gets no tag.")
        XCTAssertEqual(bonus["500"], 24)
        XCTAssertEqual(bonus["1500"], 48)
    }

    /// StoreKit hands prices over as `Decimal`s built from binary doubles, e.g. 3.990000000000001024.
    /// The first preview of the store put "BEST VALUE" on the smallest pack; this pins the maths to
    /// prices shaped like that.
    /// (StoreKit trả giá dạng `Decimal` dựng từ số double nhị phân. Bản preview đầu tiên của cửa hàng
    /// gắn nhầm "BEST VALUE" cho gói nhỏ nhất; test này khoá phép tính với giá có dạng như vậy.)
    func testStoreKitShapedPricesPickTheBiggestPack() {
        let storeKitLike = [
            TNPriceMath.PackPrice(id: "100", price: Decimal(0.99), reward: 100),
            TNPriceMath.PackPrice(id: "500", price: Decimal(3.99), reward: 500),
            TNPriceMath.PackPrice(id: "1500", price: Decimal(9.99), reward: 1500),
        ]
        XCTAssertEqual(TNPriceMath.bestValuePackID(storeKitLike), "1500")
        XCTAssertEqual(TNPriceMath.packBonus(storeKitLike)["1500"], 48)
        XCTAssertNil(TNPriceMath.packBonus(storeKitLike)["100"])
    }

    func testBestValueIsTheCheapestPerUnit() {
        XCTAssertEqual(TNPriceMath.bestValuePackID(packs), "1500")
    }

    func testNoBestValueWithoutARealChoice() {
        XCTAssertNil(TNPriceMath.bestValuePackID([packs[0]]), "A single pack is not the best of anything.")
        let flat = [
            TNPriceMath.PackPrice(id: "a", price: 1, reward: 100),
            TNPriceMath.PackPrice(id: "b", price: 5, reward: 500),
        ]
        XCTAssertNil(TNPriceMath.bestValuePackID(flat), "Equal unit prices have no best value.")
        XCTAssertTrue(TNPriceMath.packBonus(flat).isEmpty)
    }

    func testAPackThatCreditsNothingIsIgnored() {
        let broken = packs + [TNPriceMath.PackPrice(id: "zero", price: 0.99, reward: 0)]
        XCTAssertNil(TNPriceMath.PackPrice(id: "zero", price: 0.99, reward: 0).unitPrice)
        XCTAssertEqual(TNPriceMath.bestValuePackID(broken), "1500")
        XCTAssertNil(TNPriceMath.packBonus(broken)["zero"])
    }

    /// A price of 0 — a free pack, or a price StoreKit failed to parse — must not win "best value"
    /// with an infinite bonus. That is exactly what put the badge on the wrong pack in the first
    /// preview, where StoreKitTest under a comma-decimal locale read "0.99" as 0.
    /// (Giá 0 — gói miễn phí, hoặc giá StoreKit đọc sai — không được thắng "giá trị nhất" với bonus
    /// vô hạn. Đó chính là lý do bản preview đầu gắn nhãn sai gói, khi StoreKitTest dưới locale dùng
    /// dấu phẩy thập phân đọc "0.99" thành 0.)
    func testAZeroPriceNeverWins() {
        let withFree = packs + [TNPriceMath.PackPrice(id: "free", price: 0, reward: 100)]
        XCTAssertEqual(TNPriceMath.bestValuePackID(withFree), "1500")
        XCTAssertNil(TNPriceMath.packBonus(withFree)["free"])
    }

    func testStoreConfigDefaultsAndOverrides() {
        let defaults = DefaultConsumableStoreConfig()
        XCTAssertNil(defaults.currency, "nil sells every configured currency.")
        XCTAssertEqual(defaults.columns, 2)
        XCTAssertNil(defaults.mostPopularProductId, "No pack is called popular unless the app says so.")
        XCTAssertEqual(defaults.name(for: "gems"), "Gems")
        XCTAssertEqual(defaults.icon(for: "gems"), "dollarsign.circle.fill")
        XCTAssertEqual(defaults.text(.navigationTitle), "Store")
        for key in TNConsumableStoreText.allCases {
            XCTAssertFalse(key.defaultValue.isEmpty, "\(key) has no built-in text, so the store would show a blank.")
        }

        let custom = DefaultConsumableStoreConfig(
            currencyNames: ["coins": "Xu"],
            currencyIcons: ["coins": "star.circle.fill"],
            texts: [.navigationTitle: "Cửa hàng"]
        )
        XCTAssertEqual(custom.name(for: "coins"), "Xu")
        XCTAssertEqual(custom.icon(for: "coins"), "star.circle.fill")
        XCTAssertEqual(custom.text(.navigationTitle), "Cửa hàng")
        XCTAssertEqual(custom.text(.retry), "Retry")
    }

    func testThemedLikeCopiesThePaywallColoursButKeepsOwnLinks() {
        let paywall = DefaultPaywallConfig(
            privacyURL: URL(string: "https://example.com/privacy"),
            termsURL: URL(string: "https://example.com/terms"),
            accentColor: .orange,
            preferredColorScheme: .light,
            closeButtonTint: .red
        )
        let ownTerms = URL(string: "https://example.com/store-terms")
        let store = DefaultConsumableStoreConfig(termsURL: ownTerms).themed(like: paywall)
        XCTAssertEqual(store.accentColor, .orange)
        XCTAssertEqual(store.preferredColorScheme, .light)
        XCTAssertEqual(store.closeButtonTint, .red)
        XCTAssertEqual(store.privacyURL, paywall.privacyURL, "A link the store did not set comes from the paywall.")
        XCTAssertEqual(store.termsURL, ownTerms, "A link the store set is kept.")
    }
}

// MARK: - Warm-Start Cache

final class TNEntitlementCacheTests: XCTestCase {

    private let key = "tn_kit_test_cachedEntitlements"

    override func tearDown() {
        TNEntitlementCache.clear(key: key)
    }

    func testOnlyUnexpiredEntriesAreTrusted() {
        TNEntitlementCache.store([
            "live": Date().addingTimeInterval(3600),
            "lapsed": Date().addingTimeInterval(-60),
        ], key: key)
        XCTAssertEqual(TNEntitlementCache.unexpired(key: key), ["live"],
                       "Stale data must never revive a lapsed subscription.")
    }

    func testLifetimeIsStoredAsADoubleNotNull() throws {
        // NSNull is not a property-list type; one of them makes UserDefaults drop the whole write.
        TNEntitlementCache.store(["lifetime": nil], key: key)
        let raw = try XCTUnwrap(UserDefaults.standard.dictionary(forKey: key))
        XCTAssertTrue(raw["lifetime"] is Double)
        XCTAssertEqual(TNEntitlementCache.unexpired(key: key), ["lifetime"])
    }

    func testStoringNothingClearsTheCache() {
        TNEntitlementCache.store(["live": Date().addingTimeInterval(3600)], key: key)
        TNEntitlementCache.store([:], key: key)
        XCTAssertNil(UserDefaults.standard.dictionary(forKey: key))
    }
}

// MARK: - StoreKit Grants And Offers

final class TNStoreKitRulesTests: XCTestCase {

    func testALifetimePurchaseOutlastsAnySubscription() {
        let year = Date().addingTimeInterval(365 * 86_400)
        XCTAssertTrue(TNStoreKitGrants.lastsLonger(nil, than: year))
        XCTAssertFalse(TNStoreKitGrants.lastsLonger(year, than: nil))
        XCTAssertFalse(TNStoreKitGrants.lastsLonger(nil, than: nil), "A tie keeps the grant already chosen.")
    }

    func testTheLaterExpiryWins() {
        let soon = Date().addingTimeInterval(86_400)
        let later = Date().addingTimeInterval(30 * 86_400)
        XCTAssertTrue(TNStoreKitGrants.lastsLonger(later, than: soon))
        XCTAssertFalse(TNStoreKitGrants.lastsLonger(soon, than: later))
        XCTAssertFalse(TNStoreKitGrants.lastsLonger(soon, than: soon))
    }

    func testOfferSummaryWording() {
        XCTAssertEqual(TNOfferRules.summary(isFreeTrial: true, localizedPrice: "$0.00", periodText: "3 Days"), "3 Days Free Trial")
        XCTAssertEqual(TNOfferRules.summary(isFreeTrial: false, localizedPrice: "$0.99", periodText: "1 Month"), "$0.99 for 1 Month")
    }
}
