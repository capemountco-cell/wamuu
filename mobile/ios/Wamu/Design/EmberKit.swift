import Charts
import SwiftUI
import WamuCore

/// Building blocks for the dark "Ember" layout: flat charcoal cards, glowing category dots,
/// monospaced figures and two-tone headings.
enum EmberPalette {
    static let yellow = Color(hex: 0xF2C14E)
    static let green = Color(hex: 0x5FD39A)
    static let blue = Color(hex: 0x6AA8F7)
    static let pink = Color(hex: 0xF06BB4)
    static let purple = Color(hex: 0xA88BF7)
    static let orange = Color(hex: 0xF59A5B)
    static let teal = Color(hex: 0x4FD1C5)
    static let red = Color(hex: 0xF07A6A)
    static let grey = Color(hex: 0x8A8A92)

    static let selectedFill = Color(hex: 0x26262B)
    static let selectedLine = Color(hex: 0x3A3A40)

    static func color(for category: String) -> Color {
        switch category {
        case "Groceries": return yellow
        case "Dining": return green
        case "Bills & Utilities", "Housing": return blue
        case "Shopping": return pink
        case "Subscriptions", "Entertainment": return purple
        case "Transport", "Travel": return orange
        case "Health": return teal
        case "Income": return green
        case "Transfer", "Loan Payments": return grey
        default: return grey
        }
    }
}

/// A small coloured dot with a soft halo, used in place of category icons.
struct GlowDot: View {
    var color: Color
    var size: CGFloat = 10

    var body: some View {
        Circle()
            .fill(color)
            .frame(width: size, height: size)
            .shadow(color: color.opacity(0.85), radius: size * 0.6)
            .shadow(color: color.opacity(0.45), radius: size * 1.4)
            .accessibilityHidden(true)
    }
}

struct EmberCardModifier: ViewModifier {
    var padding: CGFloat

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.wamuCard, in: RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous).stroke(Color.wamuLine, lineWidth: 1))
    }
}

extension View {
    func emberCard(padding: CGFloat = 18) -> some View {
        modifier(EmberCardModifier(padding: padding))
    }

    /// Lowercase monospaced label, e.g. "pending" or "where it went · december".
    func emberMonoLabel() -> some View {
        font(WamuFont.mono(12, weight: .medium))
            .foregroundStyle(Color.wamuDim)
            .textCase(.lowercase)
    }
}

/// "December 2026" with the second part dimmed.
struct EmberHeading: View {
    var primary: String
    var secondary: String = ""
    var size: CGFloat = 34

    var body: some View {
        (Text(primary).foregroundStyle(Color.wamuInk)
            + Text(secondary.isEmpty ? "" : " " + secondary).foregroundStyle(Color.wamuDim))
            .font(.system(size: size, weight: .medium))
            .tracking(-0.8)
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
            .font(.system(size: 15, weight: .medium))
            .foregroundStyle(Color.wamuInk)
            .padding(.horizontal, 14)
            .frame(height: 38)
            .background(Color.wamuCard, in: Capsule())
            .overlay(Capsule().stroke(Color.wamuLine, lineWidth: 1))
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
                        .foregroundStyle(Color.wamuMuted)
                }
            }
            .font(.system(size: 14, weight: .medium))
            .foregroundStyle(isSelected ? Color.wamuInk : Color.wamuMuted)
            .padding(.horizontal, 14)
            .frame(height: 36)
            .background(isSelected ? EmberPalette.selectedFill : Color.clear, in: Capsule())
            .overlay(Capsule().stroke(isSelected ? EmberPalette.selectedLine : Color.wamuLine, lineWidth: 1))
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
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(Color.wamuInk)
                .padding(.horizontal, 16)
                .frame(height: 38)
                .background(EmberPalette.selectedFill, in: Capsule())
                .overlay(Capsule().stroke(EmberPalette.selectedLine, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }
}

/// A tilted dark payment card showing the account's last four digits.
struct EmberCardGraphic: View {
    var mask: String?
    var institution: String?

    var body: some View {
        RoundedRectangle(cornerRadius: 12, style: .continuous)
            .fill(LinearGradient(colors: [Color(hex: 0x2E2E34), Color(hex: 0x141416)], startPoint: .topLeading, endPoint: .bottomTrailing))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Color.white.opacity(0.08), lineWidth: 1))
            .overlay(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .fill(LinearGradient(colors: [Color(hex: 0xD9C27A), Color(hex: 0x8C7A44)], startPoint: .topLeading, endPoint: .bottomTrailing))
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
            .shadow(color: .black.opacity(0.5), radius: 14, y: 10)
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
        return top.map { entry in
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
                        .foregroundStyle(LinearGradient(colors: [curve.color.opacity(0.28), curve.color.opacity(0)], startPoint: .top, endPoint: .bottom))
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
        .shadow(color: .white.opacity(0.06), radius: 6)
        .accessibilityLabel("Spending by category this month")
    }

    private var axisDays: [Int] {
        [1, 8, 15, 22, daysInMonth]
    }
}
