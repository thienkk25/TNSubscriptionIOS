import SwiftUI

// MARK: - Shared store UI pieces (Thành phần UI dùng chung)
//
// The small pieces both built-in screens draw the same way — the subscription paywall and the
// consumable store. Kept in one place so the two screens cannot drift apart visually.
// (Các thành phần nhỏ mà cả hai màn hình có sẵn vẽ giống nhau — paywall subscription và cửa hàng
// consumable. Gom về một chỗ để hai màn hình không lệch nhau về giao diện.)

/// A small capsule label such as "BEST VALUE" or "SAVE 20%".
/// (Nhãn viên nang nhỏ như "BEST VALUE" hay "SAVE 20%".)
package struct TNBadge: View {
    let text: String
    let foreground: Color
    let background: Color

    package init(_ text: String, foreground: Color, background: Color) {
        self.text = text
        self.foreground = foreground
        self.background = background
    }

    package var body: some View {
        Text(text)
            .font(.system(size: 9, weight: .black))
            .foregroundStyle(foreground)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(background)
            .clipShape(Capsule())
    }
}

/// The toolbar's Close button. Tinted only when a tint is given, so by default it is the plain
/// system control (the standard Liquid Glass capsule on iOS 26).
/// (Nút Close trên toolbar. Chỉ tô màu khi có tint, nên mặc định nó là control chuẩn của hệ thống —
/// viên nang Liquid Glass trên iOS 26.)
package struct TNCloseButton: View {
    let title: String
    let tint: Color?
    let action: () -> Void

    package init(_ title: String, tint: Color?, action: @escaping () -> Void) {
        self.title = title
        self.tint = tint
        self.action = action
    }

    package var body: some View {
        if let tint {
            Button(title, action: action).foregroundStyle(tint)
        } else {
            Button(title, action: action)
        }
    }
}

/// The Privacy Policy and Terms of Use links; a link whose URL is `nil` is hidden.
/// (Liên kết Chính sách bảo mật và Điều khoản sử dụng; liên kết có URL `nil` sẽ bị ẩn.)
package struct TNLegalLinks: View {
    let privacyURL: URL?
    let privacyTitle: String
    let termsURL: URL?
    let termsTitle: String
    let color: Color

    package init(privacyURL: URL?, privacyTitle: String, termsURL: URL?, termsTitle: String, color: Color) {
        self.privacyURL = privacyURL
        self.privacyTitle = privacyTitle
        self.termsURL = termsURL
        self.termsTitle = termsTitle
        self.color = color
    }

    package var body: some View {
        HStack(spacing: 20) {
            if let privacyURL {
                Link(privacyTitle, destination: privacyURL)
            }
            if let termsURL {
                Link(termsTitle, destination: termsURL)
            }
        }
        .font(.caption2)
        .foregroundStyle(color)
    }
}
