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

    // Graphite & silver: a brushed-silver page, frosted white cards and graphite ink.
    // Colour is only ever a signal, shown as a small dot or as text, never as a filled card:
    // sage = fine or money in, bronze = worth a look, oxblood = act now.
    /// Page background (the top of the silver gradient).
    static let wamuCream = Color(hex: 0xF3F3F4)
    /// Card surface.
    static let wamuCard = Color(hex: 0xFFFFFF)
    /// Primary actions: graphite.
    static let wamuNavy = Color(hex: 0x16171A)
    /// Act now: oxblood. Dark enough for small text on white.
    static let wamuRed = Color(hex: 0x9B2F2A)
    static let wamuRedDeep = Color(hex: 0x7E2420)
    static let wamuRedSoft = Color(hex: 0xF4E9E8)
    /// Primary text.
    static let wamuInk = Color(hex: 0x16171A)
    /// Secondary text.
    static let wamuMuted = Color(hex: 0x5A5B62)
    static let wamuLine = Color(hex: 0xE4E5E8)
    /// Fine, or money coming in: muted sage.
    static let wamuGreen = Color(hex: 0x2F6B4F)
    static let wamuGreenDot = Color(hex: 0x3C8462)
    static let wamuGreenSoft = Color(hex: 0xE7EFEA)
    /// Partner marks stay neutral: people are told apart by name and initials, not hue.
    static let wamuPartner = Color(hex: 0x6A6B72)
    /// Worth a look: bronze. `wamuGold` is the text shade, `wamuGoldDot` the dot.
    static let wamuGold = Color(hex: 0x8A6420)
    static let wamuGoldDot = Color(hex: 0xB08433)
    static let wamuGoldSoft = Color(hex: 0xF4EEE3)
    /// Quiet fills: segmented tracks, chips.
    static let wamuSection = Color(hex: 0xDCDDE0)
    /// Secondary text in heroes and cards.
    static let wamuSilverText = Color(hex: 0x5A5B62)
    /// Card border.
    static let wamuGlowLine = Color(hex: 0xE4E5E8)
    /// Sheets and forms.
    static let wamuPanel = Color(hex: 0xEDEEF0)
    static let wamuLink = Color(hex: 0x3A3B40)
    /// Tertiary text, like the year in "December 2026".
    static let wamuDim = Color(hex: 0x6A6B72)
    /// Future, not-yet-relevant marks such as forecast days after payday.
    static let wamuSilver = Color(hex: 0xC4C5CA)
    /// Flat card tints for feature tiles.
    static let wamuTintBlue = Color(hex: 0xF6F6F7)
    static let wamuTintLilac = Color(hex: 0xF6F6F7)
}

/// The brushed-silver page: light at the top, a little deeper toward the bottom.
struct SilverPage: View {
    var body: some View {
        LinearGradient(stops: [
            .init(color: Color(hex: 0xF3F3F4), location: 0),
            .init(color: Color(hex: 0xE6E7E9), location: 0.6),
            .init(color: Color(hex: 0xDCDDE0), location: 1),
        ], startPoint: .top, endPoint: .bottom)
        .ignoresSafeArea()
    }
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

    /// Big amounts and screen titles: a quiet serif, for the high-end feel.
    static func serif(_ size: CGFloat) -> Font {
        .system(size: size, weight: .regular, design: .serif)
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
            .background(Color.wamuCard.opacity(0.78), in: RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous).stroke(Color.white.opacity(0.95), lineWidth: 1))
            .shadow(color: Color(hex: 0x1E1E28).opacity(0.06), radius: 15, y: 10)
    }
}

/// Graphite to soft grey, for the few words on a screen that matter most.
enum WamuGradient {
    static var words: LinearGradient {
        LinearGradient(colors: [Color(hex: 0x16171A), Color(hex: 0x6A6B72)], startPoint: .leading, endPoint: .trailing)
    }

    /// The round graphite badge.
    static var badge: LinearGradient {
        LinearGradient(colors: [Color(hex: 0x3A3B40), Color(hex: 0x16171A)], startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    /// Polished silver, for the selected tab and small raised buttons.
    static var silver: LinearGradient {
        LinearGradient(colors: [Color(hex: 0xFFFFFF), Color(hex: 0xC4C5CA)], startPoint: .top, endPoint: .bottom)
    }
}

/// A round, raised silver button holding one icon.
struct SilverIconButton: View {
    var symbol: String
    var label: String
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(Color(hex: 0x3A3B40))
                .frame(width: Metrics.minTouch, height: Metrics.minTouch)
                .background(LinearGradient(colors: [.white, Color(hex: 0xECECEE)], startPoint: .top, endPoint: .bottom), in: Circle())
                .overlay(Circle().stroke(Color.black.opacity(0.08), lineWidth: 1))
                .shadow(color: .black.opacity(0.05), radius: 1, y: 1)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

/// A small signal dot: sage, bronze or oxblood. No glow.
struct SignalDot: View {
    var color: Color
    var size: CGFloat = 7

    var body: some View {
        Circle()
            .fill(color)
            .frame(width: size, height: size)
            .accessibilityHidden(true)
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

/// The faint white-to-silver wash behind heroes and stat tiles.
struct SilverGradient: View {
    var body: some View { SilverGradient.fill }

    /// The same gradient as a shape style, for `.background(_:in:)`.
    static var fill: LinearGradient {
        LinearGradient(stops: [
            .init(color: Color(hex: 0xFFFFFF), location: 0),
            .init(color: Color(hex: 0xF3F3F4), location: 1),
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
            .shadow(color: Color(hex: 0x1E1E28).opacity(0.06), radius: 15, y: 10)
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
        .background(Color(hex: 0xECECEE), in: Capsule())
        .overlay(Capsule().stroke(Color(hex: 0xDCDDE0), lineWidth: 1))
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
            .accessibilityHidden(true)
    }

    private var colors: (fg: Color, bg: Color) {
        switch tone {
        case .neutral: return (Color(hex: 0x3A3B40), Color(hex: 0xEDEDEF))
        case .good: return (Color.wamuGreen, Color(hex: 0xEDEDEF))
        case .warn: return (Color.wamuRed, Color(hex: 0xEDEDEF))
        case .note: return (Color.wamuGold, Color(hex: 0xEDEDEF))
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
    var background: Color = Color(hex: 0x16171A)
    var foreground: Color = Color(hex: 0xF3F3F4)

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
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(configuration.isPressed ? Color(hex: 0xECECEE) : Color.white, in: Capsule())
            .overlay(Capsule().stroke(Color(hex: 0xE2E3E6), lineWidth: 1))
    }
}
