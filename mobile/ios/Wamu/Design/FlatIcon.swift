import SwiftUI

/// Chunky two-tone illustrations drawn on a 40×40 grid: the app's main source of colour.
struct FlatIcon: View {
    enum Kind {
        case basket, bowl, bag, car, bolt, repeatArrows, house, heart, banknote, coin
        case bell, shield, wallet, starburst, screen, plane, chat, personYellow, personBlue, split
    }

    var kind: Kind
    var size: CGFloat = 28

    var body: some View {
        Canvas { context, canvasSize in
            let scale = canvasSize.width / 40
            context.scaleBy(x: scale, y: scale)
            FlatIcon.draw(kind, in: &context)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    /// The icon for a spending category.
    static func kind(for category: String) -> Kind {
        switch category {
        case "Groceries": return .basket
        case "Dining": return .bowl
        case "Shopping": return .bag
        case "Transport": return .car
        case "Travel": return .plane
        case "Bills & Utilities": return .bolt
        case "Subscriptions", "Entertainment": return .screen
        case "Housing": return .house
        case "Health": return .heart
        case "Income": return .banknote
        case "Loan Payments": return .wallet
        default: return .coin
        }
    }

    // MARK: - Palette

    enum Ink {
        static let sky = Color(hex: 0x8FC8FF)
        static let skyDeep = Color(hex: 0x4F9AE8)
        static let cloud = Color(hex: 0xCFE6FF)
        static let butter = Color(hex: 0xFFD976)
        static let butterDeep = Color(hex: 0xF2B33D)
        static let butterLight = Color(hex: 0xFFE8A8)
        static let mint = Color(hex: 0x5BBE84)
        static let mintDeep = Color(hex: 0x3E9E66)
        static let mintLight = Color(hex: 0xA6E3BF)
        static let tomato = Color(hex: 0xF0644A)
        static let tomatoDeep = Color(hex: 0xC2412B)
        static let tomatoLight = Color(hex: 0xFF9C86)
        static let night = Color(hex: 0x2E3140)
    }

    // MARK: - Drawing

    private static func polygon(_ points: [(CGFloat, CGFloat)]) -> Path {
        Path { path in
            guard let first = points.first else { return }
            path.move(to: CGPoint(x: first.0, y: first.1))
            for point in points.dropFirst() { path.addLine(to: CGPoint(x: point.0, y: point.1)) }
            path.closeSubpath()
        }
    }

    private static func rect(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat) -> Path {
        Path(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerRadius: r, style: .continuous)
    }

    private static func circle(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat) -> Path {
        Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
    }

    private static func arc(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, from: Double, to: Double) -> Path {
        Path { path in
            path.addArc(center: CGPoint(x: x, y: y), radius: r, startAngle: .degrees(from), endAngle: .degrees(to), clockwise: false)
        }
    }

    private static func heartPath() -> Path {
        Path { path in
            path.move(to: CGPoint(x: 20, y: 33))
            path.addCurve(to: CGPoint(x: 8, y: 13), control1: CGPoint(x: 8, y: 25), control2: CGPoint(x: 5, y: 18))
            path.addCurve(to: CGPoint(x: 20, y: 14), control1: CGPoint(x: 11, y: 8), control2: CGPoint(x: 17, y: 9))
            path.addCurve(to: CGPoint(x: 32, y: 13), control1: CGPoint(x: 23, y: 9), control2: CGPoint(x: 29, y: 8))
            path.addCurve(to: CGPoint(x: 20, y: 33), control1: CGPoint(x: 35, y: 18), control2: CGPoint(x: 32, y: 25))
            path.closeSubpath()
        }
    }

    static func draw(_ kind: Kind, in context: inout GraphicsContext) {
        let thick = StrokeStyle(lineWidth: 5, lineCap: .round)
        switch kind {
        case .basket:
            context.fill(polygon([(6, 15), (34, 15), (31, 32), (9, 32)]), with: .color(Ink.mint))
            context.stroke(Path { p in p.move(to: CGPoint(x: 13, y: 15)); p.addLine(to: CGPoint(x: 18, y: 6))
                p.move(to: CGPoint(x: 27, y: 15)); p.addLine(to: CGPoint(x: 22, y: 6)) },
                           with: .color(Ink.mintDeep), style: StrokeStyle(lineWidth: 3, lineCap: .round))
            for x in [13.0, 19.0, 25.0] { context.fill(rect(x, 20, 3, 9, 1.5), with: .color(Ink.mintLight)) }
        case .bowl:
            context.fill(Path { p in p.move(to: CGPoint(x: 6, y: 19)); p.addLine(to: CGPoint(x: 34, y: 19))
                p.addArc(center: CGPoint(x: 20, y: 19), radius: 14, startAngle: .degrees(0), endAngle: .degrees(180), clockwise: false) },
                         with: .color(Ink.tomato))
            context.fill(rect(6, 17, 28, 4, 2), with: .color(Ink.tomatoDeep))
            context.stroke(Path { p in p.move(to: CGPoint(x: 24, y: 15)); p.addLine(to: CGPoint(x: 32, y: 5)) },
                           with: .color(Ink.butterDeep), style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
            context.fill(circle(14, 13, 3), with: .color(Ink.mint))
        case .bag:
            context.fill(polygon([(9, 14), (31, 14), (29, 34), (11, 34)]), with: .color(Ink.tomato))
            context.stroke(Path { p in p.move(to: CGPoint(x: 15, y: 17)); p.addLine(to: CGPoint(x: 15, y: 12))
                p.addArc(center: CGPoint(x: 20, y: 12), radius: 5, startAngle: .degrees(180), endAngle: .degrees(0), clockwise: false)
                p.addLine(to: CGPoint(x: 25, y: 17)) }, with: .color(Ink.tomatoDeep), style: StrokeStyle(lineWidth: 2.6, lineCap: .round))
        case .car:
            context.fill(polygon([(8, 22), (11, 14), (29, 14), (32, 22)]), with: .color(Ink.skyDeep))
            context.fill(rect(5, 20, 30, 10, 4), with: .color(Ink.sky))
            context.fill(rect(14, 15.5, 12, 5, 2), with: .color(Ink.cloud))
            context.fill(circle(12, 31, 3.5), with: .color(Ink.night))
            context.fill(circle(28, 31, 3.5), with: .color(Ink.night))
        case .plane:
            context.fill(polygon([(4, 22), (36, 14), (34, 19), (18, 23), (12, 33), (9, 32), (12, 24), (6, 25)]), with: .color(Ink.sky))
            context.fill(polygon([(18, 23), (34, 19), (36, 14)]), with: .color(Ink.skyDeep))
        case .bolt:
            let bolt = polygon([(22, 4), (10, 22), (19, 22), (17, 36), (30, 17), (21, 17)])
            context.fill(bolt, with: .color(Ink.butter))
            context.stroke(bolt, with: .color(Ink.butterDeep), style: StrokeStyle(lineWidth: 1.5, lineJoin: .round))
        case .repeatArrows:
            context.stroke(arc(20, 20, 11, from: 190, to: 340), with: .color(Ink.mint), style: thick)
            context.fill(polygon([(26, 9), (32, 14), (25, 17)]), with: .color(Ink.mint))
            context.stroke(arc(20, 20, 11, from: 10, to: 160), with: .color(Ink.sky), style: thick)
            context.fill(polygon([(14, 31), (8, 26), (15, 23)]), with: .color(Ink.sky))
        case .screen:
            context.fill(rect(6, 9, 28, 20, 5), with: .color(Ink.night))
            context.fill(rect(9, 12, 22, 14, 3), with: .color(Ink.sky))
            context.fill(polygon([(18, 15), (24, 19), (18, 23)]), with: .color(.white))
            context.fill(rect(15, 31, 10, 3, 1.5), with: .color(Ink.night))
        case .house:
            context.fill(polygon([(8, 20), (20, 9), (32, 20)]), with: .color(Ink.tomato))
            context.fill(rect(11, 19, 18, 14, 3), with: .color(Ink.sky))
            context.fill(rect(17, 24, 6, 9, 2), with: .color(Ink.skyDeep))
        case .heart:
            context.fill(heartPath(), with: .color(Ink.tomato))
            context.stroke(Path { p in p.move(to: CGPoint(x: 12, y: 14)); p.addQuadCurve(to: CGPoint(x: 16, y: 13), control: CGPoint(x: 14, y: 11.5)) },
                           with: .color(Ink.tomatoLight), style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
        case .banknote:
            context.fill(rect(5, 11, 30, 19, 5), with: .color(Ink.mint))
            context.fill(circle(20, 20.5, 4.5), with: .color(Ink.mintLight))
            context.fill(circle(10, 20.5, 1.8), with: .color(Ink.mintLight))
            context.fill(circle(30, 20.5, 1.8), with: .color(Ink.mintLight))
        case .coin:
            context.fill(circle(20, 21, 15), with: .color(Ink.butterDeep))
            context.fill(circle(20, 19, 15), with: .color(Ink.butter))
            var shine = context
            shine.clip(to: circle(20, 19, 15))
            shine.fill(polygon([(9, 26), (27, 8), (31, 11), (13, 29)]), with: .color(Ink.butterLight))
        case .bell:
            context.fill(Path { p in p.move(to: CGPoint(x: 20, y: 6))
                p.addCurve(to: CGPoint(x: 29, y: 17), control1: CGPoint(x: 26, y: 6), control2: CGPoint(x: 29, y: 11))
                p.addLine(to: CGPoint(x: 29, y: 24)); p.addLine(to: CGPoint(x: 32, y: 29)); p.addLine(to: CGPoint(x: 8, y: 29))
                p.addLine(to: CGPoint(x: 11, y: 24)); p.addLine(to: CGPoint(x: 11, y: 17))
                p.addCurve(to: CGPoint(x: 20, y: 6), control1: CGPoint(x: 11, y: 11), control2: CGPoint(x: 14, y: 6)) },
                         with: .color(Ink.butter))
            context.fill(circle(20, 32, 3.5), with: .color(Ink.butterDeep))
        case .shield:
            context.fill(Path { p in p.move(to: CGPoint(x: 20, y: 4)); p.addLine(to: CGPoint(x: 33, y: 9)); p.addLine(to: CGPoint(x: 33, y: 19))
                p.addCurve(to: CGPoint(x: 20, y: 36), control1: CGPoint(x: 33, y: 27), control2: CGPoint(x: 27, y: 33))
                p.addCurve(to: CGPoint(x: 7, y: 19), control1: CGPoint(x: 13, y: 33), control2: CGPoint(x: 7, y: 27))
                p.addLine(to: CGPoint(x: 7, y: 9)); p.closeSubpath() }, with: .color(Ink.sky))
            context.stroke(Path { p in p.move(to: CGPoint(x: 14, y: 20)); p.addLine(to: CGPoint(x: 18, y: 24)); p.addLine(to: CGPoint(x: 27, y: 14)) },
                           with: .color(.white), style: StrokeStyle(lineWidth: 3.5, lineCap: .round, lineJoin: .round))
        case .wallet:
            context.fill(rect(6, 9, 26, 24, 4), with: .color(Ink.sky))
            context.fill(rect(24, 17, 12, 8, 4), with: .color(Ink.butter))
            context.fill(circle(28, 21, 1.8), with: .color(Ink.butterDeep))
        case .starburst:
            var points: [(CGFloat, CGFloat)] = []
            for index in 0..<24 {
                let angle = Double(index) * .pi / 12 - .pi / 2
                let radius: Double = index % 2 == 0 ? 16 : 12.5
                points.append((CGFloat(20 + cos(angle) * radius), CGFloat(20 + sin(angle) * radius)))
            }
            context.fill(polygon(points), with: .color(Ink.tomato))
            context.fill(rect(18.5, 12, 3, 11, 1.5), with: .color(.white))
            context.fill(circle(20, 27, 1.8), with: .color(.white))
        case .chat:
            context.fill(Path { p in p.addRoundedRect(in: CGRect(x: 6, y: 5, width: 28, height: 23), cornerSize: CGSize(width: 5, height: 5))
                p.move(to: CGPoint(x: 12, y: 26)); p.addLine(to: CGPoint(x: 9, y: 34)); p.addLine(to: CGPoint(x: 18, y: 27)) },
                         with: .color(Ink.mint))
            context.fill(rect(12, 12, 16, 3, 1.5), with: .color(Ink.mintLight))
            context.fill(rect(12, 18, 10, 3, 1.5), with: .color(Ink.mintLight))
        case .personYellow, .personBlue:
            let light = kind == .personYellow ? Ink.butter : Ink.sky
            let deep = kind == .personYellow ? Ink.butterDeep : Ink.skyDeep
            context.fill(circle(20, 15, 7), with: .color(light))
            context.fill(Path { p in p.move(to: CGPoint(x: 7, y: 34))
                p.addArc(center: CGPoint(x: 20, y: 34), radius: 13, startAngle: .degrees(180), endAngle: .degrees(0), clockwise: false)
                p.closeSubpath() }, with: .color(deep))
        case .split:
            context.fill(circle(20, 20, 14), with: .color(Ink.tomato))
            context.fill(Path { p in p.move(to: CGPoint(x: 20, y: 6))
                p.addArc(center: CGPoint(x: 20, y: 20), radius: 14, startAngle: .degrees(-90), endAngle: .degrees(90), clockwise: false)
                p.closeSubpath() }, with: .color(Ink.tomatoLight))
            context.fill(rect(18.5, 6, 3, 28, 0), with: .color(.white))
        }
    }
}

/// An icon on its soft square tile, as used in lists and settings rows.
struct FlatIconTile: View {
    var kind: FlatIcon.Kind
    var size: CGFloat = 46
    var faded = false

    var body: some View {
        FlatIcon(kind: kind, size: size * 0.6)
            .frame(width: size, height: size)
            .background(FlatIconTile.tint(kind), in: RoundedRectangle(cornerRadius: size * 0.33, style: .continuous))
            .opacity(faded ? 0.55 : 1)
            .accessibilityHidden(true)
    }

    /// Each kind sits on its own pastel tile.
    static func tint(_ kind: FlatIcon.Kind) -> Color {
        switch kind {
        case .basket, .banknote, .repeatArrows: return .wamuTileMint
        case .bowl, .bolt, .coin, .starburst, .personYellow: return .wamuTileButter
        case .bag, .heart, .bell: return .wamuTilePink
        case .car, .plane, .shield, .chat, .personBlue: return .wamuTileSky
        case .wallet, .screen, .split: return .wamuTileLavender
        case .house: return .wamuTileBeige
        }
    }
}
