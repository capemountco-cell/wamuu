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

    // Dark palette: near-black pages, charcoal cards with thin outlines, and one
    // glowing colour per spending category.
    /// Page background.
    static let wamuCream = Color(hex: 0x0E0E10)
    /// Card surface.
    static let wamuCard = Color(hex: 0x18181B)
    /// Primary actions. Near-black, like the rest of the ink.
    static let wamuNavy = Color(hex: 0x2C2C31)
    /// Warnings. Dark enough for small text on white.
    static let wamuRed = Color(hex: 0xF07A6A)
    static let wamuRedDeep = Color(hex: 0xD9604F)
    static let wamuRedSoft = Color(hex: 0x2A1A19)
    /// Primary text.
    static let wamuInk = Color(hex: 0xF4F4F5)
    /// Secondary text.
    static let wamuMuted = Color(hex: 0xA1A1A8)
    static let wamuLine = Color(hex: 0x2A2A2F)
    static let wamuGreen = Color(hex: 0x6FCF97)
    static let wamuGreenSoft = Color(hex: 0x15241C)
    /// Default partner color; the real one comes from the household (see `PersonColors`).
    static let wamuPartner = Color(hex: 0x8B93F8)
    /// Joint accounts.
    static let wamuGold = Color(hex: 0xE8B35C)
    static let wamuGoldSoft = Color(hex: 0x2A2316)
    /// Quiet fills: segmented tracks, chips.
    static let wamuSection = Color(hex: 0x222226)
    /// Secondary text in heroes and glow cards.
    static let wamuSilverText = Color(hex: 0x8A8A92)
    /// Glow card border.
    static let wamuGlowLine = Color(hex: 0x2A2A2F)
    /// The grey of bottom panels.
    static let wamuPanel = Color(hex: 0x0E0E10)
    static let wamuLink = Color(hex: 0x8AB4F8)
    /// The grey second word of a heading, like the year in "December 2026".
    static let wamuDim = Color(hex: 0x6E6E76)
    /// Flat card tints for feature tiles.
    static let wamuTintBlue = Color(hex: 0x161C26)
    static let wamuTintLilac = Color(hex: 0x1C1828)
}

enum WamuFont {
    /// Headlines: medium weight and tight, so the gradient words carry the emphasis.
    static func display(_ size: CGFloat, weight: Font.Weight = .medium) -> Font {
        .system(size: size, weight: calm(weight))
    }

    static func number(_ size: CGFloat, weight: Font.Weight = .semibold) -> Font {
        .system(size: size, weight: calm(weight)).monospacedDigit()
    }

    /// Small figures and labels: deltas, masks, counts.
    static func mono(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .monospaced)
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
            .shadow(color: Color.black.opacity(0.35), radius: 12, y: 8)
    }
}

/// Periwinkle to sky to mint, for the few words on a screen that matter most.
enum WamuGradient {
    static var words: LinearGradient {
        LinearGradient(colors: [Color(hex: 0xF4F4F5), Color(hex: 0x9A9AA2)], startPoint: .leading, endPoint: .trailing)
    }

    /// The round blue badge on glow cards.
    static var badge: LinearGradient {
        LinearGradient(colors: [Color(hex: 0x3A3A40), Color(hex: 0x1E1E22)], startPoint: .topLeading, endPoint: .bottomTrailing)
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
            .init(color: Color(hex: 0x1C1C20), location: 0),
            .init(color: Color(hex: 0x161618), location: 1),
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
            .shadow(color: Color.black.opacity(0.4), radius: 14, y: 10)
    }
}

/// Small dark capsule label, e.g. "PRIVATE".
struct DarkChip: View {
    var text: String
    var symbol: String?

    var body: some View {
        HStack(spacing: 4) {
            if let symbol { Image(systemName: symbol).font(.system(size: 9, weight: .bold)) }
            Text(text).font(WamuFont.mono(10.5, weight: .medium)).tracking(0.4)
        }
        .foregroundStyle(Color.wamuMuted)
        .padding(.horizontal, 9)
        .frame(height: 22)
        .background(Color(hex: 0x222226), in: Capsule())
        .overlay(Capsule().stroke(Color(hex: 0x3A3A40), lineWidth: 1))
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
            .background(colors.bg, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).stroke(Color(hex: 0x3A3A40), lineWidth: 1))
            .accessibilityHidden(true)
    }

    private var colors: (fg: Color, bg: Color) {
        switch tone {
        case .neutral: return (Color(hex: 0xF4F4F5), Color(hex: 0x2C2C31))
        case .good: return (Color(hex: 0x6FCF97), Color(hex: 0x15241C))
        case .warn: return (Color(hex: 0xF07A6A), Color(hex: 0x2A1A19))
        case .note: return (Color(hex: 0xE8B35C), Color(hex: 0x2A2316))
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
    var background: Color = Color(hex: 0xF4F4F5)
    var foreground: Color = Color(hex: 0x0E0E10)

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
            .foregroundStyle(Color.wamuInk)
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(configuration.isPressed ? Color(hex: 0x2C2C31) : Color(hex: 0x222226), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Color(hex: 0x3A3A40), lineWidth: 1))
    }
}
