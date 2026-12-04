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

    // Light palette: white pages, outlined rounded cards with a soft glow, and
    // a periwinkle-to-mint gradient for the words that matter.
    /// Page background.
    static let wamuCream = Color.white
    /// Card surface.
    static let wamuCard = Color.white
    /// Primary actions. Near-black, like the rest of the ink.
    static let wamuNavy = Color(hex: 0x1F2328)
    /// Warnings. Dark enough for small text on white.
    static let wamuRed = Color(hex: 0xB23E2B)
    static let wamuRedDeep = Color(hex: 0x8F3022)
    static let wamuRedSoft = Color(hex: 0xFCF5F4)
    /// Primary text.
    static let wamuInk = Color(hex: 0x1F2328)
    /// Secondary text.
    static let wamuMuted = Color(hex: 0x5B6170)
    static let wamuLine = Color(hex: 0xE6E8EC)
    static let wamuGreen = Color(hex: 0x1A7A4E)
    static let wamuGreenSoft = Color(hex: 0xF3F9F6)
    /// Default partner color; the real one comes from the household (see `PersonColors`).
    static let wamuPartner = Color(hex: 0x3730A3)
    /// Joint accounts.
    static let wamuGold = Color(hex: 0x8A6A12)
    static let wamuGoldSoft = Color(hex: 0xFBF8EF)
    /// Quiet fills: segmented tracks, chips.
    static let wamuSection = Color(hex: 0xF3F4F7)
    /// Secondary text in heroes and glow cards.
    static let wamuSilverText = Color(hex: 0x5B6170)
    /// Glow card border.
    static let wamuGlowLine = Color(hex: 0xE3E7F4)
    /// The grey of bottom panels.
    static let wamuPanel = Color(hex: 0xF7F8FA)
    static let wamuLink = Color(hex: 0x2F5FD0)
    /// Flat card tints for feature tiles.
    static let wamuTintBlue = Color(hex: 0xF4F8FC)
    static let wamuTintLilac = Color(hex: 0xF7F5FC)
}

enum WamuFont {
    /// Headlines: medium weight and tight, so the gradient words carry the emphasis.
    static func display(_ size: CGFloat, weight: Font.Weight = .medium) -> Font {
        .system(size: size, weight: calm(weight))
    }

    static func number(_ size: CGFloat, weight: Font.Weight = .semibold) -> Font {
        .system(size: size, weight: calm(weight)).monospacedDigit()
    }

    /// Hairline weights vanish on white and heavy ones shout; keep between medium and semibold.
    private static func calm(_ weight: Font.Weight) -> Font.Weight {
        switch weight {
        case .ultraLight, .thin, .light, .regular: return .medium
        case .bold, .heavy, .black: return .semibold
        default: return weight
        }
    }
}

enum Metrics {
    static let cardRadius: CGFloat = 24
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
            .overlay(RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous).stroke(Color.wamuLine, lineWidth: 1.5))
            .shadow(color: Color.wamuInk.opacity(0.05), radius: 9, y: 6)
    }
}

/// Periwinkle to sky to mint, for the few words on a screen that matter most.
enum WamuGradient {
    static var words: LinearGradient {
        LinearGradient(stops: [
            .init(color: Color(hex: 0x8C90EC), location: 0),
            .init(color: Color(hex: 0xA9ADF4), location: 0.22),
            .init(color: Color(hex: 0x8C90EC), location: 0.42),
            .init(color: Color(hex: 0x5FBCEB), location: 0.62),
            .init(color: Color(hex: 0x5ED3B4), location: 1),
        ], startPoint: .leading, endPoint: .trailing)
    }

    /// The round blue badge on glow cards.
    static var badge: LinearGradient {
        LinearGradient(colors: [Color(hex: 0x4F8FDB), Color(hex: 0x6E72E6)], startPoint: .bottomLeading, endPoint: .topTrailing)
    }
}

extension View {
    /// Paints text with the brand gradient.
    func gradientText() -> some View { foregroundStyle(WamuGradient.words) }
}

/// The round gradient badge with a white dot, used on glow cards.
struct GlowBadge: View {
    var size: CGFloat = 38
    var body: some View {
        Circle()
            .fill(WamuGradient.badge)
            .frame(width: size, height: size)
            .overlay(Circle().fill(Color.white).frame(width: size * 0.37, height: size * 0.37))
            .accessibilityHidden(true)
    }
}

/// The faint blue-to-lilac wash behind glow cards and heroes.
struct SilverGradient: View {
    var body: some View { SilverGradient.fill }

    /// The same gradient as a shape style, for `.background(_:in:)`.
    static var fill: LinearGradient {
        LinearGradient(stops: [
            .init(color: Color(hex: 0xF6F8FD), location: 0),
            .init(color: Color(hex: 0xF7F6FE), location: 1),
        ], startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

/// A glow card: soft wash, light outline and a pale blue halo.
struct SilverCard<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) { content }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(22)
            .foregroundStyle(Color.wamuInk)
            .background(SilverGradient.fill, in: RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous).stroke(Color.wamuGlowLine, lineWidth: 1.5))
            .shadow(color: Color(hex: 0x78BEE6).opacity(0.16), radius: 15, y: 10)
    }
}

/// Small dark capsule label, e.g. "PRIVATE".
struct DarkChip: View {
    var text: String
    var symbol: String?

    var body: some View {
        HStack(spacing: 4) {
            if let symbol { Image(systemName: symbol).font(.system(size: 9, weight: .bold)) }
            Text(text).font(.system(size: 11, weight: .bold)).tracking(0.6)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 9)
        .frame(height: 22)
        .background(Color.wamuInk, in: Capsule())
    }
}

/// Outlined circle with initials, like a bank's logo badge.
struct InitialsTile: View {
    var text: String
    var tone: Tone = .neutral

    enum Tone { case neutral, good, warn, note }

    var body: some View {
        Text(text)
            .font(.system(size: 14, weight: .bold))
            .foregroundStyle(colors.fg)
            .frame(width: 44, height: 44)
            .background(colors.bg, in: Circle())
            .overlay(Circle().stroke(Color.wamuLine, lineWidth: 1.5))
            .accessibilityHidden(true)
    }

    private var colors: (fg: Color, bg: Color) {
        switch tone {
        case .neutral: return (Color(hex: 0x3A3F4A), Color.white)
        case .good: return (Color(hex: 0x1A5C3E), Color(hex: 0xDDF3E6))
        case .warn: return (Color(hex: 0x9A3A22), Color(hex: 0xFBE3DA))
        case .note: return (Color(hex: 0x7A5A12), Color(hex: 0xFBF0D6))
        }
    }

    static func initials(_ name: String) -> String {
        let words = name.split { !$0.isLetter && !$0.isNumber }.prefix(2)
        if words.count >= 2 { return words.compactMap(\.first).map(String.init).joined().uppercased() }
        return String((words.first ?? "?").prefix(2)).uppercased()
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
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(foreground)
            .frame(maxWidth: .infinity, minHeight: 56)
            .background(background.opacity(configuration.isPressed ? 0.85 : 1), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

struct SecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 16, weight: .medium))
            .foregroundStyle(Color.wamuMuted)
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(configuration.isPressed ? Color.wamuSection : Color.white, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(Color.wamuLine, lineWidth: 1.5))
    }
}
