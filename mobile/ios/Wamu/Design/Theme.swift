import SwiftUI

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: opacity)
    }

    /// Warm cream page background.
    static let wamuCream = Color(hex: 0xFAF4EF)
    /// Card surface.
    static let wamuCard = Color.white
    /// Brand coral red.
    static let wamuRed = Color(hex: 0xDE4A3F)
    static let wamuRedDeep = Color(hex: 0xB9342B)
    static let wamuRedSoft = Color(hex: 0xFBE3DF)
    /// Primary text.
    static let wamuInk = Color(hex: 0x1F1A17)
    /// Secondary text.
    static let wamuMuted = Color(hex: 0x8A7F78)
    static let wamuLine = Color(hex: 0xEFE6DF)
    static let wamuGreen = Color(hex: 0x2E7D55)
    static let wamuGreenSoft = Color(hex: 0xE2F1E8)
    /// Partner accent: deep evergreen.
    static let wamuPartner = Color(hex: 0x2F6B5E)
    static let wamuGold = Color(hex: 0xE5A23A)
    static let wamuSection = Color(hex: 0xF4ECE6)
}

enum WamuFont {
    /// Editorial serif used for headlines and large numbers.
    static func display(_ size: CGFloat, weight: Font.Weight = .semibold) -> Font {
        .system(size: size, weight: weight, design: .serif)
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
            .shadow(color: Color.wamuInk.opacity(0.05), radius: 12, x: 0, y: 4)
    }
}

extension View {
    func wamuCard(padding: CGFloat = 16) -> some View {
        modifier(CardBackground(padding: padding))
    }
}

struct PrimaryButtonStyle: ButtonStyle {
    var background: Color = .wamuRed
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
