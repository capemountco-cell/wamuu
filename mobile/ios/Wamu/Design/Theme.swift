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

    // Flat palette: one light gray page, white cards with a hairline border, no shadows or gradients.
    /// Page background.
    static let wamuCream = Color(hex: 0xF6F7F9)
    /// Card surface.
    static let wamuCard = Color.white
    /// Primary actions. Near-black, like the rest of the ink.
    static let wamuNavy = Color(hex: 0x1B1F24)
    /// Warnings. Dark enough for small text on white.
    static let wamuRed = Color(hex: 0xB23E2B)
    static let wamuRedDeep = Color(hex: 0x8F3022)
    static let wamuRedSoft = Color(hex: 0xFCF5F4)
    /// Primary text.
    static let wamuInk = Color(hex: 0x1B1F24)
    /// Secondary text.
    static let wamuMuted = Color(hex: 0x5C6470)
    static let wamuLine = Color(hex: 0xE6E9ED)
    static let wamuGreen = Color(hex: 0x1C7350)
    static let wamuGreenSoft = Color(hex: 0xF3F9F6)
    /// Default partner color; the real one comes from the household (see `PersonColors`).
    static let wamuPartner = Color(hex: 0x3730A3)
    /// Joint accounts.
    static let wamuGold = Color(hex: 0x8A6A12)
    static let wamuGoldSoft = Color(hex: 0xFBF8EF)
    /// Quiet fills: segmented tracks, chips.
    static let wamuSection = Color(hex: 0xECEEF1)
    static let wamuLink = Color(hex: 0x2F5FD0)
    /// Flat card tints for feature tiles.
    static let wamuTintBlue = Color(hex: 0xF4F8FC)
    static let wamuTintLilac = Color(hex: 0xF7F5FC)
}

enum WamuFont {
    /// Headlines and big figures: thin and airy. Heavy weights are lightened so nothing shouts.
    static func display(_ size: CGFloat, weight: Font.Weight = .light) -> Font {
        .system(size: size, weight: flat(weight))
    }

    static func number(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: flat(weight)).monospacedDigit()
    }

    private static func flat(_ weight: Font.Weight) -> Font.Weight {
        switch weight {
        case .black, .heavy, .bold: return .light
        case .semibold: return .regular
        default: return weight
        }
    }
}

enum Metrics {
    static let cardRadius: CGFloat = 22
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

    /// Small uppercase, widely spaced label above a card's content.
    func wamuSectionTitle() -> some View {
        font(.system(size: 11, weight: .semibold))
            .tracking(1.5)
            .textCase(.uppercase)
            .foregroundStyle(Color.wamuMuted)
    }
}

struct PrimaryButtonStyle: ButtonStyle {
    var background: Color = .wamuNavy
    var foreground: Color = .white

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 16, weight: .medium))
            .foregroundStyle(foreground)
            .frame(maxWidth: .infinity, minHeight: 54)
            .background(background.opacity(configuration.isPressed ? 0.85 : 1), in: Capsule())
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

struct SecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 16, weight: .medium))
            .foregroundStyle(Color.wamuInk)
            .frame(maxWidth: .infinity, minHeight: 54)
            .background(Color.wamuCard.opacity(configuration.isPressed ? 0.8 : 1), in: Capsule())
            .overlay(Capsule().stroke(Color(hex: 0xC9CFD6), lineWidth: 1))
    }
}
