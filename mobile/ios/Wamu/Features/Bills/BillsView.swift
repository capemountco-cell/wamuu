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

/// The Plan tab: this month's bills on a calendar, with paydays and tight days marked, and what's next.
struct BillsView: View {
    @Environment(AppModel.self) private var model
    @Environment(Session.self) private var session
    @Query(sort: \BankAccount.name) private var accounts: [BankAccount]
    @Query(filter: #Predicate<Txn> { $0.isRemoved == false }, sort: \Txn.date, order: .reverse) private var txns: [Txn]
    @State private var month = Calendar.current.dateInterval(of: .month, for: .now) ?? DateInterval(start: .now, duration: 30 * 86_400)
    @State private var selectedDay: Date?
    @State private var path = NavigationPath()

    var body: some View {
        let calendar = Calendar.current
        let snapshots = txns.map(\.snapshot)
        let subs = SubscriptionDetector().detect(in: snapshots)
        let occurrences = BillSchedule.occurrences(of: subs, in: month)
        let paydays = BillSchedule.occurrences(of: RecurringIncomeDetector().detect(in: snapshots), in: month).map(\.date)
        let outlook = ForecastOutlook(accounts: accounts, transactions: txns, session: session)
        let tightDays = outlook.days.filter { $0.balance < session.lowBalanceThreshold }.map(\.date)
        let today = calendar.startOfDay(for: .now)
        let left = occurrences.filter { !$0.isPaid && $0.date >= today }
        let paidCount = occurrences.filter(\.isPaid).count

        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    header
                    HStack(alignment: .bottom) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Still to pay this month")
                                .font(.system(size: 12))
                                .foregroundStyle(Color.wamuMuted)
                            Text(Money.format(left.reduce(0) { $0 + $1.subscription.amount }))
                                .font(WamuFont.serif(32))
                                .foregroundStyle(Color.wamuInk)
                        }
                        Spacer()
                        if !occurrences.isEmpty {
                            Text("\(paidCount) of \(occurrences.count) paid")
                                .font(.system(size: 12))
                                .foregroundStyle(Color.wamuMuted)
                                .padding(.bottom, 6)
                        }
                    }

                    CalendarCard(month: month, selectedDay: $selectedDay, occurrences: occurrences, paydays: paydays, tightDays: tightDays)

                    if let selectedDay {
                        dayDetail(selectedDay, occurrences: occurrences, paydays: paydays)
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Text("Next up").emberMonoLabel()
                        if left.isEmpty {
                            Text(subs.isEmpty
                                 ? "WAMU finds recurring bills on its own once there are a couple of months of history."
                                 : "Nothing else due this month.")
                                .font(.subheadline)
                                .foregroundStyle(Color.wamuMuted)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .emberCard(padding: 16)
                        } else {
                            VStack(spacing: 0) {
                                ForEach(Array(left.prefix(6).enumerated()), id: \.element.id) { index, item in
                                    if index > 0 { Divider().overlay(Color.wamuLine) }
                                    Button {
                                        if let last = lastCharge(for: item.subscription) { path.append(last.id) }
                                    } label: {
                                        BillRow(subscription: item.subscription, dueDate: item.date,
                                                isTight: tightDays.contains { calendar.isDate($0, inSameDayAs: item.date) })
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .emberCard(padding: 14)
                        }
                    }

                    let priceUps = subs.filter(\.hasPriceIncrease)
                    if !priceUps.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Price went up").emberMonoLabel()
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
                            .emberCard(padding: 14)
                        }
                    }
                }
                .padding(.horizontal, 22)
                .padding(.bottom, FloatingTabBar.reservedHeight + 12)
            }
            .background(SilverPage())
            .refreshable { await model.refresh(live: true) }
            .toolbar(.hidden, for: .navigationBar)
            .reportsNavigationDepth(path.count)
            .navigationDestination(for: String.self) { id in ThreadView(transactionId: id) }
        }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            EmberHeading(primary: month.start.formatted(.dateTime.month(.wide)), secondary: month.start.formatted(.dateTime.year()), size: 40)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            HStack(spacing: 6) {
                SilverIconButton(symbol: "chevron.left", label: "Previous month") { shift(-1) }
                SilverIconButton(symbol: "chevron.right", label: "Next month") { shift(1) }
            }
        }
        .padding(.top, 8)
    }

    private func dayDetail(_ day: Date, occurrences: [BillOccurrence], paydays: [Date]) -> some View {
        let calendar = Calendar.current
        let items = occurrences.filter { calendar.isDate($0.date, inSameDayAs: day) }
        let isPayday = paydays.contains { calendar.isDate($0, inSameDayAs: day) }
        return VStack(alignment: .leading, spacing: 8) {
            Text(day.formatted(.dateTime.weekday(.wide).month(.abbreviated).day())).emberMonoLabel()
            VStack(spacing: 0) {
                if isPayday {
                    HStack(spacing: 10) {
                        SignalDot(color: .wamuGreenDot)
                        Text("Payday").font(.system(size: 15, weight: .medium)).foregroundStyle(Color.wamuGreen)
                        Spacer()
                    }
                    .frame(minHeight: 44)
                }
                if items.isEmpty && !isPayday {
                    Text("No bills on this day.")
                        .font(.subheadline)
                        .foregroundStyle(Color.wamuMuted)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                }
                ForEach(items) { item in
                    BillRow(subscription: item.subscription, dueDate: item.date, isPaid: item.isPaid)
                }
            }
            .emberCard(padding: 14)
        }
    }

    private func shift(_ value: Int) {
        let calendar = Calendar.current
        guard let start = calendar.date(byAdding: .month, value: value, to: month.start),
              let interval = calendar.dateInterval(of: .month, for: start) else { return }
        withAnimation(.snappy) {
            month = interval
            selectedDay = nil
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
    /// Due on a day the balance is forecast to run thin.
    var isTight = false

    var body: some View {
        let date = dueDate ?? subscription.nextExpected
        HStack(spacing: 12) {
            CategoryIcon(category: subscription.category == "Other" ? "Subscriptions" : subscription.category, ownerColor: nil, size: 40)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(subscription.merchant)
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(Color.wamuInk)
                        .lineLimit(1)
                    if subscription.occurrences == 2 {
                        Text("New")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(Color.wamuGold)
                    }
                }
                Text(isTight ? "Leaves the balance thin" : subscription.cadence.label)
                    .font(.footnote.weight(isTight ? .medium : .regular))
                    .foregroundStyle(isTight ? Color.wamuGold : Color.wamuMuted)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 3) {
                Text(Money.format(subscription.amount))
                    .font(WamuFont.number(16))
                    .foregroundStyle(Color.wamuInk)
                if isPaid {
                    Label("Paid", systemImage: "checkmark")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(Color.wamuMuted)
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
    var month: DateInterval
    @Binding var selectedDay: Date?
    var occurrences: [BillOccurrence]
    var paydays: [Date]
    var tightDays: [Date]

    private let calendar = Calendar.current
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 6), count: 7)

    var body: some View {
        VStack(spacing: 10) {
            LazyVGrid(columns: columns, spacing: 6) {
                ForEach(Array(weekdaySymbols.enumerated()), id: \.offset) { _, symbol in
                    Text(symbol)
                        .font(WamuFont.mono(10))
                        .foregroundStyle(Color.wamuDim)
                }
                ForEach(0..<leadingBlanks, id: \.self) { _ in
                    Color.clear.frame(height: 42)
                }
                ForEach(days, id: \.self) { day in
                    dayCell(day)
                }
            }
            HStack(spacing: 14) {
                legend(Color(hex: 0x3A3B40), "Bill")
                legend(.wamuGreenDot, "Payday")
                legend(.wamuGoldDot, "Tight day")
            }
            .padding(.top, 4)
        }
        .emberCard(padding: 12)
    }

    private func legend(_ color: Color, _ title: String) -> some View {
        HStack(spacing: 5) {
            SignalDot(color: color, size: 5)
            Text(title).font(.system(size: 11)).foregroundStyle(Color.wamuMuted)
        }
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
        let isPayday = paydays.contains { calendar.isDate($0, inSameDayAs: day) }
        let isTight = !items.isEmpty && tightDays.contains { calendar.isDate($0, inSameDayAs: day) }
        let allPaid = !items.isEmpty && items.allSatisfy(\.isPaid)
        let marked = (!items.isEmpty && !allPaid) || isPayday
        let dot: Color? = isTight ? .wamuGoldDot : (isPayday ? .wamuGreenDot : (marked ? Color(hex: 0x3A3B40) : nil))
        return Button {
            selectedDay = isSelected ? nil : day
        } label: {
            VStack(spacing: 4) {
                Text("\(calendar.component(.day, from: day))")
                    .font(.system(size: 13, weight: isToday || marked ? .semibold : .regular))
                    .strikethrough(allPaid, color: Color(hex: 0x9A9BA1))
                    .foregroundStyle(isToday ? Color(hex: 0xF3F3F4) : (allPaid ? Color(hex: 0x9A9BA1) : Color(hex: 0x3A3B40)))
                if let dot {
                    SignalDot(color: dot, size: 5)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 42)
            .background {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(isToday ? Color(hex: 0x16171A) : (marked ? Color.white : Color.clear))
            }
            .overlay {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(isSelected ? Color(hex: 0x16171A) : (isTight ? Color(hex: 0xE0D3B8) : (marked && !isToday ? Color(hex: 0xE2E3E6) : Color.clear)),
                            lineWidth: isSelected ? 1.5 : 1)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(cellLabel(day, bills: items.count, isPayday: isPayday, isTight: isTight, allPaid: allPaid))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func cellLabel(_ day: Date, bills: Int, isPayday: Bool, isTight: Bool, allPaid: Bool) -> String {
        var parts = [day.formatted(.dateTime.month().day())]
        if bills > 0 { parts.append(allPaid ? "bills paid" : "\(bills) bill\(bills == 1 ? "" : "s") due") }
        if isPayday { parts.append("payday") }
        if isTight { parts.append("tight day") }
        return parts.joined(separator: ", ")
    }
}
