import SwiftData
import SwiftUI
import WamuCore

struct BillOccurrence: Identifiable {
    var id: String { "\(subscription.id)-\(date.timeIntervalSince1970)" }
    var date: Date
    var subscription: DetectedSubscription
    var isPaid: Bool
}

enum BillSchedule {
    /// Every charge of each subscription inside the given month, past (paid) and expected.
    static func occurrences(of subs: [DetectedSubscription], in month: DateInterval, today: Date = .now, calendar: Calendar = .current) -> [BillOccurrence] {
        var result: [BillOccurrence] = []
        for sub in subs {
            let component: Calendar.Component
            let step: Int
            switch sub.cadence {
            case .weekly: component = .day; step = 7
            case .monthly: component = .month; step = 1
            case .quarterly: component = .month; step = 3
            case .yearly: component = .year; step = 1
            }
            var date = sub.nextExpected
            var guardCount = 0
            while date > month.start && guardCount < 400 {
                date = calendar.date(byAdding: component, value: -step, to: date) ?? month.start
                guardCount += 1
            }
            guardCount = 0
            while date < month.end && guardCount < 400 {
                if month.contains(date) {
                    result.append(BillOccurrence(date: date, subscription: sub, isPaid: date < calendar.startOfDay(for: today) && date <= sub.lastCharged.addingTimeInterval(86_400)))
                }
                date = calendar.date(byAdding: component, value: step, to: date) ?? month.end
                guardCount += 1
            }
        }
        return result.sorted { $0.date < $1.date }
    }
}

struct BillsView: View {
    @Environment(AppModel.self) private var model
    @Query(filter: #Predicate<Txn> { $0.isRemoved == false }, sort: \Txn.date, order: .reverse) private var txns: [Txn]
    @State private var month = Calendar.current.dateInterval(of: .month, for: .now) ?? DateInterval(start: .now, duration: 30 * 86_400)
    @State private var selectedDay: Date?
    @State private var path = NavigationPath()

    var body: some View {
        let subs = SubscriptionDetector().detect(in: txns.map(\.snapshot))
        let occurrences = BillSchedule.occurrences(of: subs, in: month)
        let upcoming = subs.filter { $0.nextExpected >= Calendar.current.startOfDay(for: .now) }
        let monthlyTotal = subs.reduce(0) { $0 + $1.monthlyCost }

        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    CalendarCard(month: $month, selectedDay: $selectedDay, occurrences: occurrences)

                    if let selectedDay {
                        let dayItems = occurrences.filter { Calendar.current.isDate($0.date, inSameDayAs: selectedDay) }
                        VStack(alignment: .leading, spacing: 8) {
                            SectionHeader(title: selectedDay.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()),
                                          trailing: dayItems.isEmpty ? nil : Money.format(dayItems.reduce(0) { $0 + $1.subscription.amount }))
                            if dayItems.isEmpty {
                                Text("No bills on this day.")
                                    .font(.subheadline)
                                    .foregroundStyle(Color.wamuMuted)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .wamuCard()
                            } else {
                                VStack(spacing: 0) {
                                    ForEach(dayItems) { item in
                                        BillRow(subscription: item.subscription, dueDate: item.date, isPaid: item.isPaid)
                                    }
                                }
                                .wamuCard(padding: 12)
                            }
                        }
                    }

                    HStack(spacing: 12) {
                        StatTile(title: "Recurring / month", value: Money.format(monthlyTotal), symbol: "repeat")
                        StatTile(title: "Due in 7 days", value: Money.format(upcoming.filter { $0.nextExpected < Date(timeIntervalSinceNow: 7 * 86_400) }.reduce(0) { $0 + $1.amount }), symbol: "calendar.badge.clock")
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        SectionHeader(title: "Upcoming", trailing: "\(upcoming.count) bills")
                        if upcoming.isEmpty {
                            EmptyStateView(symbol: "calendar", title: "No bills detected yet", message: "WAMU finds recurring charges automatically once there are a couple of months of history.")
                                .wamuCard()
                        } else {
                            VStack(spacing: 0) {
                                ForEach(Array(upcoming.enumerated()), id: \.element.id) { index, sub in
                                    if index > 0 { Divider().padding(.leading, 56) }
                                    Button {
                                        if let last = lastCharge(for: sub) { path.append(last.id) }
                                    } label: {
                                        BillRow(subscription: sub)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .wamuCard(padding: 12)
                        }
                    }

                    let priceUps = subs.filter(\.hasPriceIncrease)
                    if !priceUps.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            SectionHeader(title: "Price went up")
                            VStack(spacing: 0) {
                                ForEach(priceUps) { sub in
                                    Button {
                                        if let last = lastCharge(for: sub) { path.append(last.id) }
                                    } label: {
                                        BillRow(subscription: sub)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .wamuCard(padding: 12)
                        }
                    }
                }
                .padding(Metrics.pagePadding)
            }
            .background(Color.wamuCream.ignoresSafeArea())
            .refreshable { await model.refresh(live: true) }
            .navigationTitle("Bills")
            .navigationDestination(for: String.self) { id in ThreadView(transactionId: id) }
        }
    }

    private func lastCharge(for sub: DetectedSubscription) -> Txn? {
        txns.first { MerchantNormalizer.key($0.merchant) == sub.merchantKey && $0.amount > 0 }
    }
}

struct StatTile: View {
    var title: String
    var value: String
    var symbol: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Color.wamuInk)
            Text(value)
                .font(WamuFont.display(22, weight: .bold))
                .foregroundStyle(Color.wamuInk)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(Color.wamuSilverText)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .background(SilverGradient.fill, in: RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous).stroke(Color.wamuGlowLine, lineWidth: 1.5))
    }
}

struct BillRow: View {
    var subscription: DetectedSubscription
    var dueDate: Date?
    var isPaid = false

    var body: some View {
        let date = dueDate ?? subscription.nextExpected
        HStack(spacing: 12) {
            CategoryIcon(category: subscription.category == "Other" ? "Subscriptions" : subscription.category, ownerColor: nil, size: 40)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(subscription.merchant)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Color.wamuInk)
                        .lineLimit(1)
                    if subscription.occurrences == 2 {
                        Text("NEW")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.wamuGold, in: Capsule())
                    }
                }
                Text(subscription.cadence.label)
                    .font(.footnote)
                    .foregroundStyle(Color.wamuMuted)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 3) {
                Text(Money.format(subscription.amount))
                    .font(WamuFont.number(16))
                    .foregroundStyle(Color.wamuInk)
                if isPaid {
                    Text("PAID")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.wamuGreen, in: Capsule())
                } else if subscription.hasPriceIncrease, let previous = subscription.previousAmount {
                    Label("+\(Money.format(subscription.amount - previous))", systemImage: "arrow.up")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.wamuRed)
                } else {
                    Text(dueText(date))
                        .font(.caption)
                        .foregroundStyle(Color.wamuMuted)
                }
            }
        }
        .padding(.vertical, 8)
        .frame(minHeight: 56)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private func dueText(_ date: Date) -> String {
        let calendar = Calendar.current
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: .now), to: calendar.startOfDay(for: date)).day ?? 0
        switch days {
        case ..<0: return DayFormat.short(date)
        case 0: return "Due today"
        case 1: return "Due tomorrow"
        default: return "in \(days) days"
        }
    }
}

private struct CalendarCard: View {
    @Binding var month: DateInterval
    @Binding var selectedDay: Date?
    var occurrences: [BillOccurrence]

    private let calendar = Calendar.current
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 4), count: 7)

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Text(month.start.formatted(.dateTime.month(.wide).year()).uppercased())
                    .font(.headline)
                    .tracking(0.5)
                    .foregroundStyle(Color.wamuInk)
                Spacer()
                Button { shift(-1) } label: {
                    Image(systemName: "chevron.left").frame(width: Metrics.minTouch, height: Metrics.minTouch)
                }
                .accessibilityLabel("Previous month")
                Button { shift(1) } label: {
                    Image(systemName: "chevron.right").frame(width: Metrics.minTouch, height: Metrics.minTouch)
                }
                .accessibilityLabel("Next month")
            }
            .foregroundStyle(Color.wamuInk)

            LazyVGrid(columns: columns, spacing: 4) {
                ForEach(Array(weekdaySymbols.enumerated()), id: \.offset) { _, symbol in
                    Text(symbol)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(Color.wamuMuted)
                }
                ForEach(0..<leadingBlanks, id: \.self) { _ in
                    Color.clear.frame(height: 44)
                }
                ForEach(days, id: \.self) { day in
                    dayCell(day)
                }
            }
        }
        .wamuCard()
    }

    private var weekdaySymbols: [String] {
        let symbols = calendar.veryShortStandaloneWeekdaySymbols
        let shift = calendar.firstWeekday - 1
        return Array(symbols[shift...] + symbols[..<shift])
    }

    private var leadingBlanks: Int {
        let weekday = calendar.component(.weekday, from: month.start)
        return (weekday - calendar.firstWeekday + 7) % 7
    }

    private var days: [Date] {
        let count = calendar.range(of: .day, in: .month, for: month.start)?.count ?? 30
        return (0..<count).compactMap { calendar.date(byAdding: .day, value: $0, to: month.start) }
    }

    private func dayCell(_ day: Date) -> some View {
        let items = occurrences.filter { calendar.isDate($0.date, inSameDayAs: day) }
        let isToday = calendar.isDateInToday(day)
        let isSelected = selectedDay.map { calendar.isDate($0, inSameDayAs: day) } ?? false
        return Button {
            selectedDay = isSelected ? nil : day
        } label: {
            VStack(spacing: 3) {
                Text("\(calendar.component(.day, from: day))")
                    .font(.subheadline.weight(isToday ? .bold : .regular))
                    .foregroundStyle(isToday ? .white : Color.wamuInk)
                    .frame(width: 32, height: 32)
                    .background(isToday ? Color.wamuRed : Color.clear, in: Circle())
                    .overlay(Circle().stroke(isSelected ? Color.wamuRed : Color.clear, lineWidth: 2))
                HStack(spacing: 2) {
                    ForEach(items.prefix(3)) { item in
                        Circle()
                            .fill(item.isPaid ? Color.wamuGreen : CategoryPalette.color(for: item.subscription.category))
                            .frame(width: 5, height: 5)
                    }
                }
                .frame(height: 5)
            }
            .frame(maxWidth: .infinity, minHeight: 44)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(day.formatted(.dateTime.month().day())), \(items.count) bills")
    }

    private func shift(_ value: Int) {
        guard let start = calendar.date(byAdding: .month, value: value, to: month.start),
              let interval = calendar.dateInterval(of: .month, for: start) else { return }
        withAnimation(.snappy) {
            month = interval
            selectedDay = nil
        }
    }
}
