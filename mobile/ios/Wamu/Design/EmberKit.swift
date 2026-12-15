import Charts
import SwiftUI
import WamuCore

/// Shared building blocks: white cards, small signal dots and big tight headings.
///
/// `yellow`, `green` and `red` are the three signals, in text-safe shades. Categories take the
/// playful icon palette so charts match the illustrations.
enum EmberPalette {
    static let yellow = Color.wamuGold
    static let green = Color.wamuGreen
    static let red = Color.wamuRed
    static let grey = Color(hex: 0x8A8B92)

    /// Chart series colours, most-spent first.
    static let shades: [Color] = [FlatIcon.Ink.skyDeep, FlatIcon.Ink.butterDeep, FlatIcon.Ink.mint, FlatIcon.Ink.tomato, FlatIcon.Ink.night]

    static let selectedFill = Color.white
    static let selectedLine = Color.wamuEdge

    static func color(for category: String) -> Color {
        switch category {
        case "Income", "Groceries": return FlatIcon.Ink.mint
        case "Dining", "Shopping", "Housing", "Health": return FlatIcon.Ink.tomato
        case "Bills & Utilities", "Loan Payments": return FlatIcon.Ink.butterDeep
        case "Transport", "Travel", "Subscriptions", "Entertainment": return FlatIcon.Ink.skyDeep
        default: return grey
        }
    }
}

/// A small flat dot, used in place of category icons. Kept under its old name; it no longer glows.
struct GlowDot: View {
    var color: Color
    var size: CGFloat = 10

    var body: some View {
        Circle()
            .fill(color)
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

struct EmberCardModifier: ViewModifier {
    var padding: CGFloat

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(ChunkySurface())
            .padding(.bottom, Metrics.edgeDepth)
    }
}

extension View {
    func emberCard(padding: CGFloat = 18) -> some View {
        modifier(EmberCardModifier(padding: padding))
    }

    /// Small section label, e.g. "Today" above a group of rows.
    func emberMonoLabel() -> some View {
        font(.system(size: 13, weight: .heavy, design: .rounded))
            .tracking(0.9)
            .textCase(.uppercase)
            .foregroundStyle(Color.wamuMuted)
    }
}

/// "December 2026" with the second part dimmed, bold and tight.
struct EmberHeading: View {
    var primary: String
    var secondary: String = ""
    var size: CGFloat = 34

    var body: some View {
        (Text(primary).foregroundStyle(Color.wamuInk)
            + Text(secondary.isEmpty ? "" : " " + secondary).foregroundStyle(Color.wamuMuted))
            .font(WamuFont.hero(size))
            .tracking(-size * 0.02)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
    }
}

/// The small rounded label at the top of each tab, e.g. a grid icon and "Overview".
struct EmberScreenLabel: View {
    var symbol: String
    var title: String

    var body: some View {
        Label(title, systemImage: symbol)
            .font(.system(size: 15, weight: .heavy, design: .rounded))
            .foregroundStyle(Color.wamuInk)
            .padding(.horizontal, 14)
            .frame(height: 40)
            .background(Color.white, in: Capsule())
            .overlay(Capsule().strokeBorder(Color.wamuEdge, lineWidth: 2))
    }
}

/// Pill-shaped filter button with an optional count.
struct EmberFilterButton: View {
    var title: String
    var count: Int?
    var isSelected: Bool
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Text(title)
                if let count, count > 0 {
                    Text("\(count)")
                        .font(WamuFont.mono(12, weight: .medium))
                        .foregroundStyle(isSelected ? Color.white.opacity(0.8) : Color.wamuMuted)
                }
            }
            .font(.system(size: 15, weight: .heavy, design: .rounded))
            .foregroundStyle(isSelected ? Color.white : Color.wamuInk)
            .padding(.horizontal, 16)
            .frame(height: 44)
            .background(isSelected ? Color.wamuNavy : Color.white, in: Capsule())
            .overlay(Capsule().strokeBorder(isSelected ? Color.wamuNavy : Color.wamuEdge, lineWidth: 2))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// Charcoal action button used on alert cards.
struct EmberActionButton: View {
    var title: String
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 16, weight: .heavy, design: .rounded))
                .foregroundStyle(Color.white)
                .padding(.horizontal, 18)
                .frame(height: 44)
        }
        .buttonStyle(PinkPillStyle())
    }
}

/// A small raspberry 3D pill (alert actions).
struct PinkPillStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(Capsule().fill(Color.wamuPink))
            .offset(y: configuration.isPressed ? 3 : 0)
            .background(Capsule().fill(Color.wamuPinkEdge).offset(y: 4))
            .padding(.bottom, 4)
            .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
    }
}

/// A tilted dark payment card showing the account's last four digits.
struct EmberCardGraphic: View {
    var mask: String?
    var institution: String?

    var body: some View {
        RoundedRectangle(cornerRadius: 12, style: .continuous)
            .fill(LinearGradient(colors: [Color(hex: 0xFFFFFF), Color(hex: 0xC4C5CA)], startPoint: .topLeading, endPoint: .bottomTrailing))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Color.white.opacity(0.9), lineWidth: 1))
            .overlay(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .fill(LinearGradient(colors: [Color(hex: 0xE6E7E9), Color(hex: 0x9A9BA1)], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: 22, height: 16)
                    .padding(12)
            }
            .overlay(alignment: .topTrailing) {
                Text(String((institution ?? "").prefix(4)).uppercased())
                    .font(WamuFont.mono(9, weight: .semibold))
                    .foregroundStyle(Color.wamuDim)
                    .padding(12)
            }
            .overlay(alignment: .bottomLeading) {
                Text("•••• \(mask ?? "----")")
                    .font(WamuFont.mono(11, weight: .medium))
                    .foregroundStyle(Color.wamuMuted)
                    .padding(12)
            }
            .frame(width: 128, height: 82)
            .rotationEffect(.degrees(-12))
            .shadow(color: .black.opacity(0.12), radius: 14, y: 10)
            .accessibilityHidden(true)
    }
}

/// One glowing curve per top category: daily spending this month, smoothed so each
/// burst of purchases reads as a soft hump.
struct SpendCurve: Identifiable {
    struct Point: Identifiable {
        var day: Int
        var value: Double
        var id: Int { day }
    }

    var category: String
    var color: Color
    var total: Double
    var points: [Point]
    var id: String { category }

    @MainActor
    static func build(transactions: [Txn], accountIds: Set<String>, now: Date = .now, limit: Int = 5) -> [SpendCurve] {
        let calendar = Calendar.current
        let daysInMonth = calendar.range(of: .day, in: .month, for: now)?.count ?? 30
        var byCategory: [String: [Double]] = [:]
        for txn in transactions where accountIds.contains(txn.accountId) && txn.amount > 0 {
            guard calendar.isDate(txn.date, equalTo: now, toGranularity: .month) else { continue }
            guard txn.category != "Transfer", txn.category != "Loan Payments", txn.category != "Income" else { continue }
            let day = calendar.component(.day, from: txn.date)
            var days = byCategory[txn.category] ?? Array(repeating: 0, count: daysInMonth + 1)
            if day < days.count { days[day] += txn.amount }
            byCategory[txn.category] = days
        }
        let top = byCategory
            .map { (category: $0.key, daily: $0.value, total: $0.value.reduce(0, +)) }
            .sorted { $0.total > $1.total }
            .prefix(limit)
        let sigma = 1.6
        return top.map { entry -> SpendCurve in
            var points: [Point] = []
            for day in 1...daysInMonth {
                var value = 0.0
                for (index, amount) in entry.daily.enumerated() where amount > 0 {
                    let distance = Double(day - index)
                    value += amount * exp(-(distance * distance) / (2 * sigma * sigma))
                }
                points.append(Point(day: day, value: value))
            }
            return SpendCurve(category: entry.category, color: EmberPalette.color(for: entry.category), total: entry.total, points: points)
        }
        .enumerated()
        .map { index, curve -> SpendCurve in
            // Rank, not category, picks the shade, so the curves on one chart never share a grey.
            var shaded = curve
            shaded.color = EmberPalette.shades[min(index, EmberPalette.shades.count - 1)]
            return shaded
        }
    }
}

struct SpendCurvesChart: View {
    var curves: [SpendCurve]
    var daysInMonth: Int

    var body: some View {
        Chart {
            ForEach(curves) { curve in
                ForEach(curve.points) { point in
                    AreaMark(x: .value("Day", point.day), y: .value("Spent", point.value), series: .value("Category", curve.category), stacking: .unstacked)
                        .interpolationMethod(.catmullRom)
                        .foregroundStyle(LinearGradient(colors: [curve.color.opacity(0.22), curve.color.opacity(0)], startPoint: .top, endPoint: .bottom))
                    LineMark(x: .value("Day", point.day), y: .value("Spent", point.value), series: .value("Category", curve.category))
                        .interpolationMethod(.catmullRom)
                        .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round))
                        .foregroundStyle(curve.color)
                }
            }
        }
        .chartLegend(.hidden)
        .chartYAxis(.hidden)
        .chartXScale(domain: 1...daysInMonth)
        .chartXAxis {
            AxisMarks(values: axisDays) { value in
                AxisValueLabel {
                    if let day = value.as(Int.self) {
                        Text(String(format: "%02d", day))
                            .font(WamuFont.mono(10))
                            .foregroundStyle(Color.wamuDim)
                    }
                }
            }
        }
        .accessibilityLabel("Spending by category this month")
    }

    private var axisDays: [Int] {
        [1, 8, 15, 22, daysInMonth]
    }
}
