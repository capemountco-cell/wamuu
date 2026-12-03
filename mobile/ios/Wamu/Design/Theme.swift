import SwiftUI

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: opacity)
    }

    /// "#RRGGBB" from the server or `PersonPalette`.
    init(hexString: String) {
        let digits = hexString.trimmingCharacters(in: CharacterSet(charactersIn: "# "))
        self.init(hex: UInt32(digits, radix: 16) ?? 0x111827)
    }

    /// Cool mist page background, matching the gray footer of Plaid's sheets.
    static let wamuCream = Color(hex: 0xF5F7FA)
    /// Card surface.
    static let wamuCard = Color.white
    /// Primary actions and headings.
    static let wamuNavy = Color(hex: 0x0A2540)
    /// Brand coral, used for warnings. Dark enough for small text on white.
    static let wamuRed = Color(hex: 0xC2412D)
    static let wamuRedDeep = Color(hex: 0x9A2F1F)
    static let wamuRedSoft = Color(hex: 0xFDECE8)
    /// Primary text.
    static let wamuInk = Color(hex: 0x111827)
    /// Secondary text.
    static let wamuMuted = Color(hex: 0x4B5563)
    static let wamuLine = Color(hex: 0xE3E8EF)
    static let wamuGreen = Color(hex: 0x12805C)
    static let wamuGreenSoft = Color(hex: 0xE7F4EE)
    /// Default partner color; the real one comes from the household (see `PersonColors`).
    static let wamuPartner = Color(hex: 0x3730A3)
    /// Joint accounts.
    static let wamuGold = Color(hex: 0xA16207)
    static let wamuGoldSoft = Color(hex: 0xFBF1DD)
    static let wamuSection = Color(hex: 0xEEF1F5)
    static let wamuLink = Color(hex: 0x2F5FD0)
}

enum WamuFont {
    /// Headlines: clean sans-serif so the hand-off into Plaid Link feels seamless.
    static func display(_ size: CGFloat, weight: Font.Weight = .bold) -> Font {
        .system(size: size, weight: weight == .semibold ? .bold : weight)
    }

    static func number(_ size: CGFloat, weight: Font.Weight = .semibold) -> Font {
        .system(size: size, weight: weight, design: .rounded).monospacedDigit()
    }
}

enum Metrics {
    static let cardRadius: CGFloat = 20
    static let rowRadius: CGFloat = 14
    static let pagePadding: CGFloat = 20
    static let minTouch: CGFloat = 44
}

struct CardBackground: ViewModifier {
    var padding: CGFloat = 16

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(Color.wamuCard, in: RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous).stroke(Color.wamuLine, lineWidth: 1))
    }
}

extension View {
    func wamuCard(padding: CGFloat = 16) -> some View {
        modifier(CardBackground(padding: padding))
    }
}

struct PrimaryButtonStyle: ButtonStyle {
    var background: Color = .wamuNavy
    var foreground: Color = .white

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(foreground)
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(background.opacity(configuration.isPressed ? 0.85 : 1), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

struct SecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(Color.wamuInk)
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(Color.wamuCard.opacity(configuration.isPressed ? 0.8 : 1), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Color.wamuLine, lineWidth: 1))
    }
}
