import SwiftUI

// MARK: - DefaultConsumableStoreConfig

/// Configuration for the built-in consumable store — the same type in every engine.
/// (Cấu hình cho cửa hàng consumable có sẵn — cùng một kiểu ở mọi engine.)
///
/// The store works like the default paywall — one config, every field optional — but it is built
/// for selling coins, gems and credits: a wallet with the live balance on top, a grid of packs
/// that grow with their size, "+X% bonus" and "Best value" tags, and a "+500" celebration when a
/// purchase lands. Pass this to `TNConsumableStoreView(config:)` in SwiftUI or to
/// `TNConsumableManager.shared.presentDefaultStore(from:config:)` in UIKit.
/// (Cửa hàng hoạt động giống paywall mặc định — một config, mọi thuộc tính đều tuỳ chọn — nhưng được
/// làm riêng cho việc bán coin, gem, credit: ví hiện số dư trực tiếp ở trên, lưới các gói to dần theo
/// số lượng, nhãn "+X% bonus" và "Giá trị nhất", và hiệu ứng "+500" khi mua xong. Truyền vào
/// `TNConsumableStoreView(config:)` trong SwiftUI hoặc
/// `TNConsumableManager.shared.presentDefaultStore(from:config:)` trong UIKit.)
///
/// ```swift
/// TNConsumableStoreView(config: DefaultConsumableStoreConfig(
///     currency: "coins",
///     currencyNames: ["coins": "Gold"],
///     currencyIcons: ["coins": "star.circle.fill"],
///     mostPopularProductId: "com.app.500coins",
///     texts: [.navigationTitle: "Cửa hàng"]
/// ))
///
/// // Your paywall's colours, the store's own layout (Màu của paywall, bố cục của cửa hàng):
/// DefaultConsumableStoreConfig(currency: "coins").themed(like: paywallConfig)
/// ```
public struct DefaultConsumableStoreConfig {

    // MARK: - Content

    /// Which currency to sell. `nil` (the default) sells every configured currency, with a
    /// switcher at the top when there is more than one.
    /// (Bán loại tiền nào. `nil` (mặc định) bán mọi loại tiền đã cấu hình, có nút chuyển ở trên khi
    /// có nhiều hơn một loại.)
    public var currency: String?

    /// Display names per currency, e.g. `["coins": "Coins"]`. A currency not listed is shown
    /// capitalised (`"gems"` → `"Gems"`) and translated through your `Localizable` file with that
    /// key.
    /// (Tên hiển thị theo loại tiền, ví dụ `["coins": "Xu"]`. Loại tiền không có trong danh sách sẽ
    /// được viết hoa chữ đầu — `"gems"` → `"Gems"` — và dịch qua file `Localizable` với key đó.)
    public var currencyNames: [String: String]

    /// SF Symbols names per currency, e.g. `["gems": "diamond.fill"]`. A currency not listed uses
    /// `defaultCurrencyIcon`.
    /// (Tên SF Symbols theo loại tiền, ví dụ `["gems": "diamond.fill"]`. Loại tiền không có trong danh
    /// sách dùng `defaultCurrencyIcon`.)
    public var currencyIcons: [String: String]

    /// The SF Symbols name for a currency with no entry in `currencyIcons`.
    /// (Tên SF Symbols cho loại tiền không có trong `currencyIcons`.)
    public var defaultCurrencyIcon: String

    /// A line under the balance, e.g. "Coins unlock new levels." `nil` shows nothing.
    /// (Một dòng dưới số dư, ví dụ "Xu dùng để mở màn chơi mới." `nil` thì không hiện.)
    public var message: String?

    /// Show the wallet with the current balance. Defaults to `true`.
    /// (Hiện ví với số dư hiện tại. Mặc định `true`.)
    public var showBalance: Bool

    /// How many pack tiles per row, 1 to 3. Defaults to `2`.
    /// (Số ô gói trên mỗi hàng, từ 1 tới 3. Mặc định `2`.)
    public var columns: Int

    /// Show the App Store description of each pack inside its tile. Defaults to `false`.
    /// (Hiện mô tả App Store của mỗi gói trong ô. Mặc định `false`.)
    public var showProductDescription: Bool

    /// Show a "+X% bonus" tag on packs that give more per unit than the smallest deal.
    /// Defaults to `true`.
    /// (Hiện nhãn "+X% bonus" trên gói cho nhiều hơn mỗi đơn vị so với gói kém nhất. Mặc định `true`.)
    public var showBonusBadge: Bool

    /// Show the "Best value" ribbon. Defaults to `true`.
    /// (Hiện ruy băng "Giá trị nhất". Mặc định `true`.)
    public var showBestValueBadge: Bool

    /// The pack with the "Best value" ribbon. `nil` picks the cheapest per unit automatically.
    /// (Gói có ruy băng "Giá trị nhất". `nil` tự chọn gói có đơn giá rẻ nhất.)
    public var bestValueProductId: String?

    /// The pack with the "Most popular" ribbon. `nil` (the default) shows none.
    /// (Gói có ruy băng "Phổ biến nhất". `nil` (mặc định) thì không hiện.)
    public var mostPopularProductId: String?

    /// Close the store after a successful purchase, once the user taps the button.
    /// Defaults to `false`.
    /// (Đóng cửa hàng sau khi mua thành công, khi người dùng bấm nút. Mặc định `false`.)
    public var dismissAfterPurchase: Bool

    /// Called on the main actor after a pack is bought and credited, with the reward that was added.
    /// Use it for analytics or to unlock what the user was buying for.
    /// (Gọi trên main actor sau khi một gói được mua và cộng, kèm số lượng đã cộng. Dùng cho
    /// analytics hoặc để mở thứ người dùng đang muốn mua.)
    public var onPurchaseCompleted: ((_ product: TNConsumableProduct, _ reward: Int) -> Void)?

    /// Privacy Policy URL. `nil` hides the link.
    /// (URL Chính sách bảo mật. `nil` sẽ ẩn liên kết.)
    public var privacyURL: URL?

    /// Terms of Use URL. `nil` hides the link.
    /// (URL Điều khoản sử dụng. `nil` sẽ ẩn liên kết.)
    public var termsURL: URL?

    // MARK: - Theme

    /// The currency colour: coin icons, the balance, ribbons. (Màu của tiền: icon coin, số dư, ruy băng.)
    public var accentColor: Color
    /// The "+X% bonus" tag colour. (Màu nhãn "+X% bonus".)
    public var bonusColor: Color
    /// Screen background, top to bottom. (Nền màn hình, từ trên xuống dưới.)
    public var backgroundGradient: LinearGradient
    /// Primary text. (Màu chữ chính.)
    public var textPrimaryColor: Color
    /// Secondary text. (Màu chữ phụ.)
    public var textSecondaryColor: Color
    /// Muted text (legal footnote). (Màu chữ mờ — chú thích pháp lý.)
    public var textMutedColor: Color
    /// Wallet and pack tile background. (Màu nền ví và ô gói.)
    public var tileColor: Color
    /// Background of a tile with a ribbon. (Màu nền ô có ruy băng.)
    public var highlightedTileColor: Color
    /// Gradient of the price buttons. (Gradient của nút giá.)
    public var buttonGradient: LinearGradient
    /// Text colour on the price buttons. (Màu chữ trên nút giá.)
    public var buttonTextColor: Color
    /// Preferred colour scheme. `nil` follows the system. (Giao diện sáng/tối. `nil` theo hệ thống.)
    public var preferredColorScheme: ColorScheme?
    /// Text colour of the Close button. `nil` leaves it to the system.
    /// (Màu chữ nút Close. `nil` để hệ thống tự quyết.)
    public var closeButtonTint: Color?

    // MARK: - Texts

    /// Replacements for any text in the store. Anything not in the dictionary keeps its built-in
    /// text. See `TNConsumableStoreText` for every key.
    /// (Chữ thay thế cho mọi chữ trong cửa hàng. Chữ nào không có trong dictionary thì giữ nguyên.
    /// Xem `TNConsumableStoreText` để biết mọi key.)
    public var texts: [TNConsumableStoreText: String]

    /// The text to show for `key`: your replacement if set, otherwise the built-in text.
    /// (Chữ hiển thị cho `key`: chữ thay thế của bạn nếu có, nếu không thì chữ có sẵn.)
    public func text(_ key: TNConsumableStoreText) -> String {
        texts[key] ?? key.defaultValue
    }

    /// The display name for a currency: your `currencyNames` entry, otherwise the capitalised ID
    /// looked up in your app's `Localizable` file — so `"coins"` is translated through the key
    /// `"Coins"` without any code.
    /// (Tên hiển thị của một loại tiền: giá trị trong `currencyNames`, nếu không có thì ID viết hoa chữ
    /// đầu, được tra trong file `Localizable` của app — nên `"coins"` được dịch qua key `"Coins"` mà
    /// không cần viết code.)
    public func name(for currency: String) -> String {
        if let name = currencyNames[currency] { return name }
        let key = currency.capitalized
        return Bundle.main.localizedString(forKey: key, value: key, table: nil)
    }

    /// The SF Symbols name for a currency. (Tên SF Symbols của một loại tiền.)
    public func icon(for currency: String) -> String {
        currencyIcons[currency] ?? defaultCurrencyIcon
    }

    /// A copy that takes its colours from a paywall config, so the store matches your brand while
    /// keeping its own layout. The paywall's `premiumGradient` becomes the price buttons.
    /// (Bản sao lấy màu từ config paywall, để cửa hàng đúng màu thương hiệu mà vẫn giữ bố cục riêng.
    /// `premiumGradient` của paywall thành màu nút giá.)
    public func themed(like paywall: DefaultPaywallConfig) -> DefaultConsumableStoreConfig {
        var copy = self
        copy.accentColor = paywall.accentColor
        copy.bonusColor = paywall.secondaryColor
        copy.backgroundGradient = LinearGradient(
            colors: [paywall.backgroundColor, paywall.backgroundColor],
            startPoint: .top, endPoint: .bottom
        )
        copy.textPrimaryColor = paywall.textPrimaryColor
        copy.textSecondaryColor = paywall.textSecondaryColor
        copy.textMutedColor = paywall.textMutedColor
        copy.tileColor = paywall.cardColor
        copy.highlightedTileColor = paywall.cardLightColor
        copy.buttonGradient = paywall.premiumGradient
        copy.preferredColorScheme = paywall.preferredColorScheme
        copy.closeButtonTint = paywall.closeButtonTint
        copy.privacyURL = copy.privacyURL ?? paywall.privacyURL
        copy.termsURL = copy.termsURL ?? paywall.termsURL
        return copy
    }

    // MARK: - Init

    public init(
        currency: String? = nil,
        currencyNames: [String: String] = [:],
        currencyIcons: [String: String] = [:],
        defaultCurrencyIcon: String = "dollarsign.circle.fill",
        message: String? = nil,
        showBalance: Bool = true,
        columns: Int = 2,
        showProductDescription: Bool = false,
        showBonusBadge: Bool = true,
        showBestValueBadge: Bool = true,
        bestValueProductId: String? = nil,
        mostPopularProductId: String? = nil,
        dismissAfterPurchase: Bool = false,
        onPurchaseCompleted: ((_ product: TNConsumableProduct, _ reward: Int) -> Void)? = nil,
        privacyURL: URL? = nil,
        termsURL: URL? = nil,
        accentColor: Color = Color(red: 1.0, green: 0.78, blue: 0.24),
        bonusColor: Color = Color(red: 0.35, green: 0.90, blue: 0.55),
        backgroundGradient: LinearGradient = LinearGradient(
            colors: [Color(red: 0.16, green: 0.10, blue: 0.33), Color(red: 0.05, green: 0.04, blue: 0.12)],
            startPoint: .top, endPoint: .bottom
        ),
        textPrimaryColor: Color = .white,
        textSecondaryColor: Color = Color.white.opacity(0.65),
        textMutedColor: Color = Color.white.opacity(0.4),
        tileColor: Color = Color.white.opacity(0.07),
        highlightedTileColor: Color = Color(red: 1.0, green: 0.78, blue: 0.24).opacity(0.14),
        buttonGradient: LinearGradient = LinearGradient(
            colors: [Color(red: 0.30, green: 0.85, blue: 0.45), Color(red: 0.12, green: 0.62, blue: 0.34)],
            startPoint: .top, endPoint: .bottom
        ),
        buttonTextColor: Color = .white,
        preferredColorScheme: ColorScheme? = .dark,
        closeButtonTint: Color? = nil,
        texts: [TNConsumableStoreText: String] = [:]
    ) {
        self.currency = currency
        self.currencyNames = currencyNames
        self.currencyIcons = currencyIcons
        self.defaultCurrencyIcon = defaultCurrencyIcon
        self.message = message
        self.showBalance = showBalance
        self.columns = columns
        self.showProductDescription = showProductDescription
        self.showBonusBadge = showBonusBadge
        self.showBestValueBadge = showBestValueBadge
        self.bestValueProductId = bestValueProductId
        self.mostPopularProductId = mostPopularProductId
        self.dismissAfterPurchase = dismissAfterPurchase
        self.onPurchaseCompleted = onPurchaseCompleted
        self.privacyURL = privacyURL
        self.termsURL = termsURL
        self.accentColor = accentColor
        self.bonusColor = bonusColor
        self.backgroundGradient = backgroundGradient
        self.textPrimaryColor = textPrimaryColor
        self.textSecondaryColor = textSecondaryColor
        self.textMutedColor = textMutedColor
        self.tileColor = tileColor
        self.highlightedTileColor = highlightedTileColor
        self.buttonGradient = buttonGradient
        self.buttonTextColor = buttonTextColor
        self.preferredColorScheme = preferredColorScheme
        self.closeButtonTint = closeButtonTint
        self.texts = texts
    }
}

// MARK: - TNConsumableStoreText

/// Every piece of text in the built-in consumable store that an app can replace through
/// `DefaultConsumableStoreConfig.texts`.
/// (Mọi chữ trong cửa hàng consumable có sẵn mà app có thể thay qua
/// `DefaultConsumableStoreConfig.texts`.)
///
/// Not listed here (Không có ở đây):
/// - Currency names — use `currencyNames`. (Tên loại tiền — dùng `currencyNames`.)
/// - `"+%d%% BONUS"`, which has a placeholder and so is overridable only through your
///   `Localizable` file — a placeholder typed wrong crashes.
///   (`"+%d%% BONUS"` có placeholder nên chỉ ghi đè được qua file `Localizable` — gõ sai placeholder
///   sẽ crash.)
public enum TNConsumableStoreText: String, CaseIterable, Hashable, Sendable {
    /// "Store"
    case navigationTitle
    /// "Close"
    case close
    /// "Your balance"
    case balance
    /// "Products could not be loaded."
    case productsUnavailable
    /// "Retry"
    case retry
    /// "BEST VALUE"
    case bestValue
    /// "MOST POPULAR"
    case mostPopular
    /// "Purchase complete"
    case purchaseSuccessTitle
    /// "Awesome!"
    case purchaseSuccessButton
    /// "OK"
    case ok
    /// "Purchase Failed"
    case purchaseFailedTitle
    /// "Waiting for Approval"
    case purchasePendingTitle
    /// "Your purchase needs to be approved before it can complete. Your balance updates automatically once it is."
    case purchasePendingMessage
    /// "Payment received"
    case creditDelayedTitle
    /// "Your payment went through. The items will be added as soon as we can reach the server."
    case creditDelayedMessage
    /// "Privacy Policy"
    case privacyPolicy
    /// "Terms of Use"
    case termsOfUse
    /// "Payment will be charged to your Apple ID. Items are used up as you spend them and cannot be restored."
    case legalDisclaimer
    /// "The store is not available right now."
    case storeUnavailable

    /// The built-in English text, looked up in your app's `Localizable` file first.
    /// (Chữ tiếng Anh có sẵn, được tra trong file `Localizable` của app trước.)
    public var defaultValue: String {
        switch self {
        case .navigationTitle: return NSLocalizedString("Store", comment: "")
        case .close: return NSLocalizedString("Close", comment: "")
        case .balance: return NSLocalizedString("Your balance", comment: "")
        case .productsUnavailable: return NSLocalizedString("Products could not be loaded.", comment: "")
        case .retry: return NSLocalizedString("Retry", comment: "")
        case .bestValue: return NSLocalizedString("BEST VALUE", comment: "")
        case .mostPopular: return NSLocalizedString("MOST POPULAR", comment: "")
        case .purchaseSuccessTitle: return NSLocalizedString("Purchase complete", comment: "")
        case .purchaseSuccessButton: return NSLocalizedString("Awesome!", comment: "")
        case .ok: return NSLocalizedString("OK", comment: "")
        case .purchaseFailedTitle: return NSLocalizedString("Purchase Failed", comment: "")
        case .purchasePendingTitle: return NSLocalizedString("Waiting for Approval", comment: "")
        case .purchasePendingMessage: return NSLocalizedString("Your purchase needs to be approved before it can complete. Your balance updates automatically once it is.", comment: "")
        case .creditDelayedTitle: return NSLocalizedString("Payment received", comment: "")
        case .creditDelayedMessage: return NSLocalizedString("Your payment went through. The items will be added as soon as we can reach the server.", comment: "")
        case .privacyPolicy: return NSLocalizedString("Privacy Policy", comment: "")
        case .termsOfUse: return NSLocalizedString("Terms of Use", comment: "")
        case .legalDisclaimer: return NSLocalizedString("Payment will be charged to your Apple ID. Items are used up as you spend them and cannot be restored.", comment: "")
        case .storeUnavailable: return NSLocalizedString("The store is not available right now.", comment: "")
        }
    }
}
