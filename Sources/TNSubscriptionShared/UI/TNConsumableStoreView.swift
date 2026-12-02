import SwiftUI
import StoreKit
import UIKit

// MARK: - TNConsumableStoreView

/// The built-in consumable store — the same view in every engine. It is laid out for selling
/// currency, not subscriptions: a wallet with the live balance, a grid of packs that grow with
/// their size, "+X% bonus" and ribbon tags, and a "+500" celebration when a purchase lands.
/// Style it with `DefaultConsumableStoreConfig`.
/// (Cửa hàng consumable có sẵn — cùng một view ở mọi engine. Bố cục dành cho việc bán tiền ảo, không
/// phải subscription: ví hiện số dư trực tiếp, lưới các gói to dần theo số lượng, nhãn "+X% bonus" và
/// ruy băng, và hiệu ứng "+500" khi mua xong. Tuỳ chỉnh bằng `DefaultConsumableStoreConfig`.)
///
/// Call `TNConsumableManager.configure(products:)` first; the store loads the products itself.
/// (Gọi `TNConsumableManager.configure(products:)` trước; cửa hàng tự tải sản phẩm.)
///
/// ```swift
/// .sheet(isPresented: $showStore) {
///     TNConsumableStoreView(config: DefaultConsumableStoreConfig(currency: "coins"))
/// }
/// ```
///
/// Need a completely different layout? Build your own view on `TNConsumableManager.shared`
/// (`storeProducts`, `consumableProduct(for:)`, `purchaseAsync(product:)`, `balances`) — the
/// store itself uses nothing else.
/// (Cần bố cục khác hẳn? Tự dựng view trên `TNConsumableManager.shared` — chính cửa hàng này cũng
/// chỉ dùng những API đó.)
public struct TNConsumableStoreView: View {

    private let config: DefaultConsumableStoreConfig

    public init(config: DefaultConsumableStoreConfig = DefaultConsumableStoreConfig()) {
        self.config = config
    }

    public var body: some View {
        if let manager = TNConsumableManager.shared {
            TNConsumableStoreScreen(manager: manager, config: config)
        } else {
            TNConsumableStoreUnavailable(config: config)
        }
    }
}

// MARK: - UIKit Presentation

extension TNConsumableManager {

    /// Presents the built-in store modally from UIKit.
    /// (Hiển thị cửa hàng có sẵn dạng modal từ UIKit.)
    ///
    /// ```swift
    /// TNConsumableManager.shared.presentDefaultStore(from: self, config: DefaultConsumableStoreConfig(
    ///     currency: "coins"
    /// ))
    /// ```
    @MainActor
    public func presentDefaultStore(
        from viewController: UIViewController,
        config: DefaultConsumableStoreConfig = DefaultConsumableStoreConfig()
    ) {
        TNPaywallPresentation.present(TNConsumableStoreView(config: config), from: viewController)
    }
}

// MARK: - Not Configured

/// Shown instead of crashing when the store is opened before `configure(products:)`.
/// (Hiện thay vì crash khi cửa hàng được mở trước `configure(products:)`.)
private struct TNConsumableStoreUnavailable: View {
    let config: DefaultConsumableStoreConfig
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ZStack {
                config.backgroundGradient.ignoresSafeArea()
                Text(config.text(.storeUnavailable))
                    .foregroundStyle(config.textSecondaryColor)
                    .multilineTextAlignment(.center)
                    .padding()
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    TNCloseButton(config.text(.close), tint: config.closeButtonTint) { dismiss() }
                }
            }
        }
        .preferredColorScheme(config.preferredColorScheme)
        .onAppear {
            TNLog.error("[Consumable] TNConsumableStoreView was shown before TNConsumableManager.configure(products:); there is nothing to sell.")
        }
    }
}

// MARK: - Store Screen

private struct TNConsumableStoreScreen: View {

    @ObservedObject var manager: TNConsumableManager
    let config: DefaultConsumableStoreConfig

    @Environment(\.dismiss) private var dismiss
    @State private var selectedCurrency: String?
    @State private var purchasingID: String?
    @State private var celebration: Celebration?
    @State private var activeAlert: StoreAlert?

    /// A loaded App Store product paired with your definition of it.
    /// (Một sản phẩm App Store đã tải, ghép với định nghĩa của bạn.)
    private struct Pack: Identifiable {
        let product: Product
        let item: TNConsumableProduct
        /// 1 (smallest) to 3 (largest), for the size of the pile drawn on the tile.
        /// (1 — nhỏ nhất — tới 3 — lớn nhất, quyết định độ to của đống coin vẽ trên ô.)
        let tier: Int
        var id: String { product.id }
    }

    private struct Celebration: Equatable {
        let reward: Int
        let currency: String
    }

    private enum StoreAlert: Identifiable {
        case failed(String)
        case pending
        case creditDelayed

        var id: String {
            switch self {
            case .failed(let message): return "failed-\(message)"
            case .pending: return "pending"
            case .creditDelayed: return "creditDelayed"
            }
        }
    }

    // MARK: Derived State

    /// Every currency this store sells. (Mọi loại tiền cửa hàng này bán.)
    private var currencies: [String] {
        if let currency = config.currency { return [currency] }
        return manager.currencies
    }

    /// The currency on screen now. (Loại tiền đang hiển thị.)
    private var currentCurrency: String {
        if let selectedCurrency, currencies.contains(selectedCurrency) { return selectedCurrency }
        return currencies.first ?? ""
    }

    /// The current currency's packs, cheapest first, each with its size tier.
    /// (Các gói của loại tiền hiện tại, rẻ nhất trước, kèm bậc kích thước.)
    private var packs: [Pack] {
        let matched = manager.storeProducts.compactMap { product -> (Product, TNConsumableProduct)? in
            guard let item = manager.consumableProduct(for: product.id), item.currency == currentCurrency else { return nil }
            return (product, item)
        }
        let rewards = Array(Set(matched.map(\.1.reward))).sorted()
        return matched.map { product, item in
            Pack(product: product, item: item, tier: Self.tier(of: item.reward, among: rewards))
        }
    }

    private static func tier(of reward: Int, among rewards: [Int]) -> Int {
        guard rewards.count > 1, let index = rewards.firstIndex(of: reward) else { return 2 }
        return 1 + Int((Double(index) / Double(rewards.count - 1) * 2).rounded())
    }

    private var gridColumns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: 12, alignment: .top), count: min(max(config.columns, 1), 3))
    }

    // MARK: Body

    var body: some View {
        NavigationStack {
            ZStack {
                config.backgroundGradient.ignoresSafeArea()

                ScrollView(showsIndicators: false) {
                    VStack(spacing: 20) {
                        if currencies.count > 1 { currencySwitcher }
                        if config.showBalance { wallet }
                        packsSection
                        footer
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 32)
                }
            }
            .navigationTitle(config.text(.navigationTitle))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    TNCloseButton(config.text(.close), tint: config.closeButtonTint) { dismiss() }
                }
            }
        }
        .overlay {
            if let celebration {
                celebrationOverlay(celebration)
                    .transition(.opacity.combined(with: .scale(scale: 0.9)))
            }
        }
        .animation(.spring(response: 0.4, dampingFraction: 0.75), value: celebration)
        .preferredColorScheme(config.preferredColorScheme)
        .task {
            // Already loaded (prices rarely change within a session): show them at once rather
            // than flashing a spinner. A previous failure left the list empty, so it retries.
            if manager.storeProducts.isEmpty {
                await manager.loadProductsAsync()
            }
        }
        .alert(item: $activeAlert) { alert in
            switch alert {
            case .failed(let message):
                return Alert(
                    title: Text(config.text(.purchaseFailedTitle)),
                    message: Text(message),
                    dismissButton: .default(Text(config.text(.ok)))
                )
            case .pending:
                return Alert(
                    title: Text(config.text(.purchasePendingTitle)),
                    message: Text(config.text(.purchasePendingMessage)),
                    dismissButton: .default(Text(config.text(.ok)))
                )
            case .creditDelayed:
                return Alert(
                    title: Text(config.text(.creditDelayedTitle)),
                    message: Text(config.text(.creditDelayedMessage)),
                    dismissButton: .default(Text(config.text(.ok)))
                )
            }
        }
    }

    // MARK: Currency Switcher

    private var currencySwitcher: some View {
        HStack(spacing: 8) {
            ForEach(currencies, id: \.self) { currency in
                let isSelected = currency == currentCurrency
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) { selectedCurrency = currency }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: config.icon(for: currency))
                        Text(config.name(for: currency))
                    }
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(isSelected ? Color.black : config.textSecondaryColor)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 9)
                    .background(isSelected ? config.accentColor : config.tileColor)
                    .clipShape(Capsule())
                }
                .buttonStyle(.plain)
            }
            Spacer(minLength: 0)
        }
    }

    // MARK: Wallet

    private var wallet: some View {
        let balance = manager.balance(for: currentCurrency)

        return VStack(spacing: 6) {
            Text(config.text(.balance))
                .font(.caption.weight(.bold))
                .foregroundStyle(config.textSecondaryColor)
                .textCase(.uppercase)
                .tracking(1.4)

            HStack(spacing: 10) {
                Image(systemName: config.icon(for: currentCurrency))
                    .font(.system(size: 34, weight: .bold))
                    .foregroundStyle(config.accentColor)
                    .shadow(color: config.accentColor.opacity(0.6), radius: 10)
                Text(balance.formatted())
                    .font(.system(size: 46, weight: .heavy, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(config.textPrimaryColor)
                    .tnNumericTransition()
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
            }
            .animation(.spring(response: 0.5, dampingFraction: 0.7), value: balance)

            Text(config.name(for: currentCurrency))
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(config.accentColor)

            if let message = config.message {
                Text(message)
                    .font(.footnote)
                    .foregroundStyle(config.textSecondaryColor)
                    .multilineTextAlignment(.center)
                    .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 20)
        .padding(.horizontal, 16)
        .background(
            ZStack {
                config.tileColor
                RadialGradient(
                    colors: [config.accentColor.opacity(0.22), .clear],
                    center: .top, startRadius: 0, endRadius: 220
                )
            }
        )
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .stroke(config.accentColor.opacity(0.3), lineWidth: 1)
        )
    }

    // MARK: Packs

    @ViewBuilder
    private var packsSection: some View {
        let packs = packs
        if manager.isLoadingProducts && packs.isEmpty {
            ProgressView()
                .tint(config.accentColor)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 40)
        } else if packs.isEmpty {
            unavailableCard
        } else {
            let prices = packs.map { TNPriceMath.PackPrice(id: $0.id, price: $0.product.price, reward: $0.item.reward) }
            let bonuses = config.showBonusBadge ? TNPriceMath.packBonus(prices) : [:]
            let bestValueID = config.showBestValueBadge
                ? (config.bestValueProductId ?? TNPriceMath.bestValuePackID(prices))
                : nil

            LazyVGrid(columns: gridColumns, spacing: 12) {
                ForEach(packs) { pack in
                    packTile(pack, bonus: bonuses[pack.id], ribbon: ribbon(for: pack.id, bestValueID: bestValueID))
                }
            }
            // Room for the ribbons that sit on the first row's top edge.
            .padding(.top, 10)
        }
    }

    private func ribbon(for id: String, bestValueID: String?) -> String? {
        if id == config.mostPopularProductId { return config.text(.mostPopular) }
        if id == bestValueID { return config.text(.bestValue) }
        return nil
    }

    private var unavailableCard: some View {
        VStack(spacing: 12) {
            Image(systemName: config.icon(for: currentCurrency))
                .font(.largeTitle)
                .foregroundStyle(config.textMutedColor)
            Text(manager.loadError ?? config.text(.productsUnavailable))
                .font(.footnote)
                .foregroundStyle(config.textSecondaryColor)
                .multilineTextAlignment(.center)
            Button(config.text(.retry)) {
                manager.loadProducts()
            }
            .font(.subheadline.weight(.bold))
            .foregroundStyle(config.accentColor)
        }
        .frame(maxWidth: .infinity)
        .padding(24)
        .background(config.tileColor)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private func packTile(_ pack: Pack, bonus: Int?, ribbon: String?) -> some View {
        let isBuyingThis = purchasingID == pack.id
        let isHighlighted = ribbon != nil

        return Button {
            buy(pack)
        } label: {
            VStack(spacing: 8) {
                TNCurrencyPile(icon: config.icon(for: pack.item.currency), tier: pack.tier, color: config.accentColor)
                    .padding(.top, 10)

                VStack(spacing: 0) {
                    Text(pack.item.reward.formatted())
                        .font(.system(size: 26, weight: .heavy, design: .rounded))
                        .foregroundStyle(config.textPrimaryColor)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                    Text(config.name(for: pack.item.currency))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(config.textSecondaryColor)
                }

                // Always laid out, hidden when there is no bonus, so every tile in a row lines up.
                Text(String(format: NSLocalizedString("+%d%% BONUS", comment: ""), bonus ?? 0))
                    .font(.system(size: 10, weight: .black))
                    .foregroundStyle(config.bonusColor)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(config.bonusColor.opacity(0.16))
                    .clipShape(Capsule())
                    .opacity(bonus == nil ? 0 : 1)

                if config.showProductDescription, !pack.product.description.isEmpty {
                    Text(pack.product.description)
                        .font(.caption2)
                        .foregroundStyle(config.textMutedColor)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                }

                Group {
                    if isBuyingThis {
                        ProgressView().tint(config.buttonTextColor)
                    } else {
                        Text(pack.product.displayPrice)
                            .font(.subheadline.weight(.heavy))
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 22)
                .padding(.vertical, 9)
                .foregroundStyle(config.buttonTextColor)
                .background(config.buttonGradient)
                .clipShape(Capsule())
                .padding(.top, 2)
            }
            .padding(12)
            .frame(maxWidth: .infinity)
            .background(isHighlighted ? config.highlightedTileColor : config.tileColor)
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .stroke(
                        isHighlighted ? config.accentColor : config.textPrimaryColor.opacity(0.08),
                        lineWidth: isHighlighted ? 1.5 : 1
                    )
            )
            .overlay(alignment: .top) {
                if let ribbon {
                    Text(ribbon)
                        .font(.system(size: 10, weight: .black))
                        .foregroundStyle(Color.black)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(config.accentColor)
                        .clipShape(Capsule())
                        .offset(y: -10)
                }
            }
        }
        .buttonStyle(.plain)
        // One purchase at a time: StoreKit would queue a second sheet behind the first.
        .disabled(manager.isPurchasing)
        .opacity(manager.isPurchasing && !isBuyingThis ? 0.5 : 1)
    }

    // MARK: Celebration

    private func celebrationOverlay(_ celebration: Celebration) -> some View {
        ZStack {
            Color.black.opacity(0.6).ignoresSafeArea()

            VStack(spacing: 12) {
                TNCurrencyPile(icon: config.icon(for: celebration.currency), tier: 3, color: config.accentColor)
                    .scaleEffect(1.4)
                    .padding(.vertical, 16)

                Text("+\(celebration.reward.formatted())")
                    .font(.system(size: 48, weight: .heavy, design: .rounded))
                    .foregroundStyle(config.accentColor)
                Text(config.name(for: celebration.currency))
                    .font(.headline)
                    .foregroundStyle(config.textPrimaryColor)
                Text(config.text(.purchaseSuccessTitle))
                    .font(.subheadline)
                    .foregroundStyle(config.textSecondaryColor)

                Button {
                    self.celebration = nil
                    if config.dismissAfterPurchase { dismiss() }
                } label: {
                    Text(config.text(.purchaseSuccessButton))
                        .font(.headline.weight(.heavy))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .foregroundStyle(config.buttonTextColor)
                        .background(config.buttonGradient)
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                .padding(.top, 8)
            }
            .padding(24)
            .frame(maxWidth: 320)
            .background(
                config.backgroundGradient
                    .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 28, style: .continuous)
                    .stroke(config.accentColor.opacity(0.4), lineWidth: 1)
            )
            .padding(.horizontal, 32)
        }
    }

    // MARK: Footer

    private var footer: some View {
        VStack(spacing: 10) {
            TNLegalLinks(
                privacyURL: config.privacyURL, privacyTitle: config.text(.privacyPolicy),
                termsURL: config.termsURL, termsTitle: config.text(.termsOfUse),
                color: config.textMutedColor
            )
            Text(config.text(.legalDisclaimer))
                .font(.caption2)
                .foregroundStyle(config.textMutedColor)
                .multilineTextAlignment(.center)
        }
        .padding(.top, 4)
    }

    // MARK: Actions

    private func buy(_ pack: Pack) {
        purchasingID = pack.id
        Task { @MainActor in
            defer { purchasingID = nil }
            do {
                let reward = try await manager.purchaseAsync(product: pack.product)
                config.onPurchaseCompleted?(pack.item, reward)
                celebration = Celebration(reward: reward, currency: pack.item.currency)
            } catch TNConsumableManager.ConsumableError.userCancelled {
                return  // the user's own choice is not an error worth an alert
            } catch TNConsumableManager.ConsumableError.purchasePending {
                activeAlert = .pending
            } catch TNConsumableManager.ConsumableError.creditDelayed {
                // Paid but not credited yet: an error alert would read as "you were charged for
                // nothing". (Đã trả tiền nhưng chưa được cộng: báo lỗi sẽ khiến user nghĩ mất tiền.)
                activeAlert = .creditDelayed
            } catch {
                activeAlert = .failed(error.localizedDescription)
            }
        }
    }
}

// MARK: - Currency Pile

/// One, two or three currency icons stacked into a pile — bigger packs, bigger pile.
/// (Một, hai hoặc ba icon tiền xếp thành đống — gói càng lớn, đống càng to.)
private struct TNCurrencyPile: View {
    let icon: String
    let tier: Int
    let color: Color

    private struct Coin {
        let x: CGFloat
        let y: CGFloat
        let size: CGFloat
    }

    private var coins: [Coin] {
        switch tier {
        case ...1: return [Coin(x: 0, y: 0, size: 36)]
        case 2: return [Coin(x: -11, y: 5, size: 30), Coin(x: 11, y: -3, size: 34)]
        default: return [Coin(x: -16, y: 9, size: 28), Coin(x: 16, y: 9, size: 28), Coin(x: 0, y: -8, size: 34)]
        }
    }

    var body: some View {
        ZStack {
            Circle()
                .fill(color.opacity(0.25))
                .frame(width: 64, height: 64)
                .blur(radius: 14)
            ForEach(coins.indices, id: \.self) { index in
                let coin = coins[index]
                Image(systemName: icon)
                    .font(.system(size: coin.size, weight: .bold))
                    .foregroundStyle(color)
                    .shadow(color: .black.opacity(0.35), radius: 2, y: 1)
                    .offset(x: coin.x, y: coin.y)
            }
        }
        .frame(height: 60)
    }
}

// MARK: - Helpers

private extension View {
    /// Rolls the digits when the balance changes, where the OS supports it (iOS 17+).
    /// (Cuộn từng chữ số khi số dư thay đổi, nếu hệ điều hành hỗ trợ — iOS 17+.)
    @ViewBuilder
    func tnNumericTransition() -> some View {
        if #available(iOS 17.0, *) {
            contentTransition(.numericText())
        } else {
            self
        }
    }
}
