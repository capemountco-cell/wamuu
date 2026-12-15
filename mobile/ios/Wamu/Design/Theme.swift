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

    // Warm and chunky: a cream page, white cards with a thick beige border and a raised bottom
    // edge, heavy rounded type in dark plum ink, and raspberry 3D buttons. Colour lives in the
    // pastel icon tiles. Signals: green = fine or money in, amber = worth a look, raspberry = act now.
    /// Page background.
    static let wamuCream = Color(hex: 0xFAF7F2)
    /// Card surface.
    static let wamuCard = Color(hex: 0xFFFFFF)
    /// Card borders and the raised bottom edge under cards and buttons.
    static let wamuEdge = Color(hex: 0xEDE6DD)
    /// The main call to action: raspberry, with a darker edge beneath it.
    static let wamuPink = Color(hex: 0xD42A55)
    static let wamuPinkEdge = Color(hex: 0x9E1A3E)
    static let wamuPinkSoft = Color(hex: 0xFDE4EA)
    /// Dark pills: selected chips and segments.
    static let wamuNavy = Color(hex: 0x2A2230)
    /// Act now. Dark enough for small text on white.
    static let wamuRed = Color(hex: 0xB81F49)
    static let wamuRedDeep = Color(hex: 0x9E1A3E)
    static let wamuRedSoft = Color(hex: 0xFDE4EA)
    /// Primary text.
    static let wamuInk = Color(hex: 0x2A2230)
    /// Secondary text.
    static let wamuMuted = Color(hex: 0x6E6577)
    /// Dividers inside cards.
    static let wamuLine = Color(hex: 0xF3EEE7)
    /// Fine, or money coming in.
    static let wamuGreen = Color(hex: 0x16754E)
    static let wamuGreenDot = Color(hex: 0x23B27A)
    static let wamuGreenSoft = Color(hex: 0xDDF2E7)
    /// Partner accents.
    static let wamuPartner = Color(hex: 0x1F6FCC)
    /// Worth a look: amber. `wamuGold` is the text shade, `wamuGoldDot` the dot and rings.
    static let wamuGold = Color(hex: 0x8A5A00)
    static let wamuGoldDot = Color(hex: 0xE0A400)
    static let wamuGoldSoft = Color(hex: 0xFFF1CC)
    /// Quiet fills: segmented tracks, chips, icon tiles.
    static let wamuSection = Color(hex: 0xF2EDE6)
    static let wamuSilverText = Color(hex: 0x6E6577)
    static let wamuGlowLine = Color(hex: 0xEDE6DD)
    /// Sheets and forms.
    static let wamuPanel = Color(hex: 0xF6F2EC)
    static let wamuLink = Color(hex: 0x1F6FCC)
    /// Tertiary text and inactive icons.
    static let wamuDim = Color(hex: 0x8C8392)
    /// Marks that don't matter yet, like forecast days after payday.
    static let wamuSilver = Color(hex: 0xDDD5CB)
    static let wamuBlue = Color(hex: 0x1F6FCC)
    static let wamuTintBlue = Color(hex: 0xE1EEFB)
    static let wamuTintLilac = Color(hex: 0xEEE6FB)
    /// Pastel tiles behind icons.
    static let wamuTileMint = Color(hex: 0xDDF2E7)
    static let wamuTileButter = Color(hex: 0xFFF1CC)
    static let wamuTilePink = Color(hex: 0xFDE4EA)
    static let wamuTileSky = Color(hex: 0xE1EEFB)
    static let wamuTileLavender = Color(hex: 0xEEE6FB)
    static let wamuTileBeige = Color(hex: 0xF2EDE6)
}

/// The page: warm cream.
struct WamuPage: View {
    var body: some View {
        Color.wamuCream.ignoresSafeArea()
    }
}

enum WamuFont {
    /// Headlines and labels: heavy and rounded.
    static func display(_ size: CGFloat, weight: Font.Weight = .medium) -> Font {
        .system(size: size, weight: chunky(weight), design: .rounded)
    }

    static func number(_ size: CGFloat, weight: Font.Weight = .semibold) -> Font {
        .system(size: size, weight: chunky(weight), design: .rounded).monospacedDigit()
    }

    /// Small figures and labels: deltas, masks, counts. Rounded, with even-width digits.
    static func mono(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: chunky(weight), design: .rounded).monospacedDigit()
    }

    /// Big amounts and screen titles: black weight. Pair with `.tracking(-size * 0.02)`.
    static func hero(_ size: CGFloat) -> Font {
        .system(size: size, weight: .black, design: .rounded)
    }

    /// Thin weights vanish on cream; the look is chunky, so every weight steps up.
    private static func chunky(_ weight: Font.Weight) -> Font.Weight {
        switch weight {
        case .ultraLight, .thin, .light, .regular: return .semibold
        case .medium: return .bold
        case .semibold, .bold: return .heavy
        default: return .black
        }
    }
}

enum Metrics {
    static let cardRadius: CGFloat = 24
    static let rowRadius: CGFloat = 16
    /// How far the raised edge shows beneath cards and buttons.
    static let edgeDepth: CGFloat = 4
    static let pagePadding: CGFloat = 20
    static let minTouch: CGFloat = 44
}

/// The raised surface behind cards: a white fill, a thick beige border and a beige edge
/// showing beneath, so the card looks like a chunky tile sitting on the page.
struct ChunkySurface: View {
    var radius: CGFloat = Metrics.cardRadius
    var fill: Color = .wamuCard
    var edge: Color = .wamuEdge
    var depth: CGFloat = Metrics.edgeDepth
    var border: CGFloat = 2

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        ZStack {
            shape.fill(edge).offset(y: depth)
            shape.fill(fill)
            shape.strokeBorder(edge, lineWidth: border)
        }
    }
}

struct CardBackground: ViewModifier {
    var padding: CGFloat = 16

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(ChunkySurface())
            .padding(.bottom, Metrics.edgeDepth)
    }
}

/// Raspberry, for the few words on a screen that matter most.
enum WamuGradient {
    static var words: LinearGradient {
        LinearGradient(colors: [Color(hex: 0xD42A55), Color(hex: 0xB81F49)], startPoint: .leading, endPoint: .trailing)
    }

    /// The round raspberry badge.
    static var badge: LinearGradient {
        LinearGradient(colors: [Color(hex: 0xE2315D), Color(hex: 0xB81F49)], startPoint: .topLeading, endPoint: .bottomTrailing)
    }

}

/// A round white button holding one icon, with a beige border and raised edge.
struct RoundIconButton: View {
    var symbol: String
    var label: String
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 17, weight: .bold, design: .rounded))
                .foregroundStyle(Color.wamuInk)
                .frame(width: 46, height: 46)
        }
        .buttonStyle(ChunkyIconButtonStyle())
        .accessibilityLabel(label)
    }
}

/// Presses a round chunky button down onto its edge.
struct ChunkyIconButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(Circle().fill(Color.white))
            .overlay(Circle().strokeBorder(Color.wamuEdge, lineWidth: 2))
            .offset(y: configuration.isPressed ? 2 : 0)
            .background(Circle().fill(Color.wamuEdge).offset(y: 3))
            .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
    }
}

/// A small signal dot: green, amber or red.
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

/// A white card fill for heroes and stat tiles.
struct SilverGradient: View {
    var body: some View { SilverGradient.fill }

    /// The same gradient as a shape style, for `.background(_:in:)`.
    static var fill: LinearGradient {
        LinearGradient(stops: [
            .init(color: Color(hex: 0xFFFFFF), location: 0),
            .init(color: Color(hex: 0xFFFFFF), location: 1),
        ], startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

/// A hero card: the chunky white surface with roomier padding.
struct SilverCard<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) { content }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(22)
            .foregroundStyle(Color.wamuInk)
            .background(ChunkySurface())
            .padding(.bottom, Metrics.edgeDepth)
    }
}

/// Small dark capsule label, e.g. "PRIVATE".
struct DarkChip: View {
    var text: String
    var symbol: String?

    var body: some View {
        HStack(spacing: 4) {
            if let symbol { Image(systemName: symbol).font(.system(size: 9, weight: .bold)) }
            Text(text).font(.system(size: 11, weight: .heavy, design: .rounded)).tracking(0.4)
        }
        .foregroundStyle(Color(hex: 0x5A4E44))
        .padding(.horizontal, 9)
        .frame(height: 22)
        .background(Color.wamuTileBeige, in: Capsule())
    }
}

/// Outlined circle with initials, like a bank's logo badge.
struct InitialsTile: View {
    var text: String
    var tone: Tone = .neutral

    enum Tone { case neutral, good, warn, note }

    var body: some View {
        Text(text)
            .font(.system(size: 15, weight: .heavy, design: .rounded))
            .foregroundStyle(colors.fg)
            .frame(width: 46, height: 46)
            .background(colors.bg, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
            .accessibilityHidden(true)
    }

    private var colors: (fg: Color, bg: Color) {
        switch tone {
        case .neutral: return (Color.wamuInk, Color.wamuTileBeige)
        case .good: return (Color.wamuGreen, Color.wamuGreenSoft)
        case .warn: return (Color.wamuRed, Color.wamuRedSoft)
        case .note: return (Color.wamuGold, Color.wamuGoldSoft)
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
        font(.system(size: 13, weight: .heavy, design: .rounded))
            .tracking(0.9)
            .textCase(.uppercase)
            .foregroundStyle(Color.wamuMuted)
    }
}

/// The chunky 3D pill: a coloured top sitting on a darker edge, pressed down when tapped.
struct PrimaryButtonStyle: ButtonStyle {
    var background: Color = .wamuPink
    var foreground: Color = .white

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 18, weight: .heavy, design: .rounded))
            .foregroundStyle(foreground)
            .frame(maxWidth: .infinity, minHeight: 56)
            .background(Capsule().fill(background))
            .offset(y: configuration.isPressed ? 3 : 0)
            .background(
                Capsule().fill(background).overlay(Capsule().fill(Color.black.opacity(0.28))).offset(y: 5)
            )
            .padding(.bottom, 5)
            .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
    }
}

struct SecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 17, weight: .heavy, design: .rounded))
            .foregroundStyle(Color.wamuInk)
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(Capsule().fill(Color.white))
            .overlay(Capsule().strokeBorder(Color.wamuEdge, lineWidth: 2))
            .offset(y: configuration.isPressed ? 3 : 0)
            .background(Capsule().fill(Color.wamuEdge).offset(y: 4))
            .padding(.bottom, 4)
            .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
    }
}
