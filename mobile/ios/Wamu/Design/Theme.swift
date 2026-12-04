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

    // Silver palette: a brushed-silver hero up top, a soft gray page, plain white rounded cards.
    /// Page background.
    static let wamuCream = Color(hex: 0xF2F3F5)
    /// Card surface.
    static let wamuCard = Color.white
    /// Primary actions. Near-black, like the rest of the ink.
    static let wamuNavy = Color(hex: 0x14181D)
    /// Warnings. Dark enough for small text on white.
    static let wamuRed = Color(hex: 0xB23E2B)
    static let wamuRedDeep = Color(hex: 0x8F3022)
    static let wamuRedSoft = Color(hex: 0xFCF5F4)
    /// Primary text.
    static let wamuInk = Color(hex: 0x14181D)
    /// Secondary text.
    static let wamuMuted = Color(hex: 0x5A626C)
    static let wamuLine = Color(hex: 0xE8EAED)
    static let wamuGreen = Color(hex: 0x1A7A4E)
    static let wamuGreenSoft = Color(hex: 0xF3F9F6)
    /// Default partner color; the real one comes from the household (see `PersonColors`).
    static let wamuPartner = Color(hex: 0x3730A3)
    /// Joint accounts.
    static let wamuGold = Color(hex: 0x8A6A12)
    static let wamuGoldSoft = Color(hex: 0xFBF8EF)
    /// Quiet fills: segmented tracks, chips.
    static let wamuSection = Color(hex: 0xE6E8EB)
    /// Secondary text on the silver hero.
    static let wamuSilverText = Color(hex: 0x3E4650)
    static let wamuLink = Color(hex: 0x2F5FD0)
    /// Flat card tints for feature tiles.
    static let wamuTintBlue = Color(hex: 0xF4F8FC)
    static let wamuTintLilac = Color(hex: 0xF7F5FC)
}

enum WamuFont {
    /// Headlines and big figures: bold and tight, like a banking app's balance.
    static func display(_ size: CGFloat, weight: Font.Weight = .bold) -> Font {
        .system(size: size, weight: solid(weight))
    }

    static func number(_ size: CGFloat, weight: Font.Weight = .bold) -> Font {
        .system(size: size, weight: solid(weight)).monospacedDigit()
    }

    /// Thin weights from the earlier flat look read as washed out on silver; keep everything solid.
    private static func solid(_ weight: Font.Weight) -> Font.Weight {
        switch weight {
        case .ultraLight, .thin, .light, .regular: return .bold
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
    }
}

/// Brushed silver, light at the top left and deeper at the bottom right.
struct SilverGradient: View {
    var body: some View { SilverGradient.fill }

    /// The same gradient as a shape style, for `.background(_:in:)`.
    static var fill: LinearGradient {
        LinearGradient(stops: [
            .init(color: Color(hex: 0xF8F9FA), location: 0),
            .init(color: Color(hex: 0xE2E5E9), location: 0.45),
            .init(color: Color(hex: 0xC4CAD1), location: 1),
        ], startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

/// A silver summary card: label, big figure and a short line under it.
struct SilverCard<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) { content }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(22)
            .foregroundStyle(Color.wamuInk)
            .background(SilverGradient.fill, in: RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous).stroke(Color.white.opacity(0.7), lineWidth: 1))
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

/// Rounded square with initials or a symbol, softly tinted, like the activity rows in the reference.
struct InitialsTile: View {
    var text: String
    var tone: Tone = .neutral

    enum Tone { case neutral, good, warn, note }

    var body: some View {
        Text(text)
            .font(.system(size: 14, weight: .bold))
            .foregroundStyle(colors.fg)
            .frame(width: 44, height: 44)
            .background(colors.bg, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .accessibilityHidden(true)
    }

    private var colors: (fg: Color, bg: Color) {
        switch tone {
        case .neutral: return (Color(hex: 0x3D4650), Color(hex: 0xE6E8EB))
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
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(background.opacity(configuration.isPressed ? 0.85 : 1), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

struct SecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(Color.wamuInk)
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(Color.white.opacity(configuration.isPressed ? 0.25 : 0.4), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Color.wamuInk.opacity(0.25), lineWidth: 1.5))
    }
}
