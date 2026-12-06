import SwiftData
import SwiftUI
import WamuCore

/// First tab: one number (safe to spend until payday), the next two weeks of checking, the one
/// thing that needs a look, and this month at a glance.
struct HomeView: View {
    var selectTab: (AppTab) -> Void

    @Environment(AppModel.self) private var model
    @Environment(Session.self) private var session
    @Query(sort: \BankAccount.name) private var accounts: [BankAccount]
    @Query(filter: #Predicate<Txn> { $0.isRemoved == false }, sort: \Txn.date, order: .reverse) private var txns: [Txn]
    @Query(filter: #Predicate<StoredAlert> { $0.isDismissed == false }, sort: \StoredAlert.createdAt, order: .reverse) private var alerts: [StoredAlert]
    @Query private var people: [Person]
    @AppStorage("wamu.hideAmounts") private var hideAmounts = false
    @State private var path = NavigationPath()
    @State private var sheet: HomeSheet?

    enum HomeSheet: String, Identifiable {
        case settings, accounts, alerts, insights, together
        var id: String { rawValue }
    }

    var body: some View {
        let summary = PersonalSummary(accounts: accounts, transactions: txns, session: session)
        let outlook = ForecastOutlook(accounts: accounts, transactions: txns, session: session)

        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    header
                    statusLine
                    if session.mode == .live && accounts.isEmpty {
                        ConnectBankCard()
                    } else {
                        hero(summary: summary, outlook: outlook)
                        if !outlook.days.isEmpty {
                            forecastCard(outlook)
                        }
                        if let alert = sortedAlerts.first {
                            alertRow(alert, more: sortedAlerts.count - 1)
                        }
                        HStack(alignment: .top, spacing: 10) {
                            spentCard
                            billsCard
                        }
                        if session.splittingEnabled, session.jointEnabled {
                            togetherCard
                        }
                    }
                    if session.jointEnabled, session.mode == .live, session.partnerName == nil, let code = session.inviteCode {
                        InvitePartnerCard(code: code)
                    }
                }
                .padding(.horizontal, 22)
                .padding(.bottom, FloatingTabBar.reservedHeight + 12)
            }
            .background(SilverPage())
            .refreshable { await model.refresh(live: true) }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: String.self) { id in
                ThreadView(transactionId: id)
            }
            .reportsNavigationDepth(path.count)
            .sheet(item: $sheet) { which in
                Group {
                    switch which {
                    case .settings: SettingsView()
                    case .accounts: AccountsTab()
                    case .alerts: AlertsTab()
                    case .insights: InsightsView()
                    case .together: TogetherView()
                    }
                }
                .presentationDragIndicator(.visible)
            }
        }
    }

    // MARK: - Header

    private var header: some View {
        let colors = Household.palette(session: session)
        let me = people.first(where: \.isMe)
        let partner = people.first { !$0.isMe }
        return HStack(spacing: 10) {
            HStack(spacing: -10) {
                PersonAvatar(name: session.myName, photo: me?.avatarData, color: colors.mine, softColor: colors.mineSoft, size: 36)
                if session.jointEnabled, let name = session.partnerName {
                    PersonAvatar(name: name, photo: partner?.avatarData, color: colors.partner, softColor: colors.partnerSoft, size: 36)
                }
            }
            Text(greeting)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(Color.wamuInk)
                .lineLimit(1)
            Spacer()
            SilverIconButton(symbol: "building.columns", label: "Accounts") { sheet = .accounts }
            SilverIconButton(symbol: "slider.horizontal.3", label: "Settings") { sheet = .settings }
        }
        .padding(.top, 8)
    }

    private var greeting: String {
        if session.jointEnabled, let partner = session.partnerName?.split(separator: " ").first {
            return "\(session.greetingName) & \(partner)"
        }
        let hour = Calendar.current.component(.hour, from: .now)
        let part = hour < 12 ? "Good morning" : hour < 18 ? "Good afternoon" : "Good evening"
        return session.greetingName.isEmpty ? part : "\(part), \(session.greetingName)"
    }

    @ViewBuilder
    private var statusLine: some View {
        if model.isSyncing {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small).tint(Color.wamuMuted)
                Text("Updating from your bank…")
            }
            .font(.system(size: 12))
            .foregroundStyle(Color.wamuMuted)
        }
    }

    // MARK: - Safe to spend

    private func hero(summary: PersonalSummary, outlook: ForecastOutlook) -> some View {
        let until = summary.nextPayday.map { "UNTIL \($0.formatted(.dateTime.weekday(.abbreviated).day()).uppercased())" } ?? "AFTER BILLS"
        return VStack(alignment: .leading, spacing: 6) {
            Text("SAFE TO SPEND · \(until)")
                .emberMonoLabel()
            Button {
                hideAmounts.toggle()
            } label: {
                amountText(summary.safeToSpend, size: 68)
            }
            .buttonStyle(.plain)
            .accessibilityHint(hideAmounts ? "Shows amounts" : "Hides amounts")
            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    SignalDot(color: outlook.signal.dot, size: 6)
                    Text(outlook.signal.label)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(outlook.signal.text)
                }
                if let perDay = perDay(summary) {
                    Text("·").foregroundStyle(Color(hex: 0x84858C))
                    Text(perDay)
                        .font(.system(size: 13))
                        .foregroundStyle(Color.wamuMuted)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
            }
            .padding(.top, 4)
        }
        .padding(.top, 6)
        .accessibilityElement(children: .combine)
    }

    private func perDay(_ summary: PersonalSummary) -> String? {
        guard !hideAmounts, let payday = summary.nextPayday, summary.safeToSpend > 0 else { return nil }
        let calendar = Calendar.current
        let days = max(1, calendar.dateComponents([.day], from: calendar.startOfDay(for: .now), to: calendar.startOfDay(for: payday)).day ?? 1)
        return "\(Money.format(summary.safeToSpend / Double(days), showCents: false)) a day until payday"
    }

    /// Big serif amount with the cents set smaller and lighter.
    private func amountText(_ value: Double, size: CGFloat) -> Text {
        if hideAmounts {
            return Text("••••").font(WamuFont.serif(size)).foregroundStyle(Color.wamuInk)
        }
        let full = Money.format(value)
        let parts = full.split(separator: ".", maxSplits: 1)
        let whole = Text(String(parts.first ?? Substring(full))).font(WamuFont.serif(size)).foregroundStyle(Color.wamuInk)
        guard parts.count == 2 else { return whole }
        return whole + Text("." + parts[1]).font(WamuFont.serif(size * 0.58)).foregroundStyle(Color(hex: 0x84858C))
    }

    // MARK: - Forecast

    private func forecastCard(_ outlook: ForecastOutlook) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Text("CHECKING · NEXT \(outlook.days.count) DAYS")
                    .emberMonoLabel()
                Spacer(minLength: 8)
                if let low = outlook.lowest, !hideAmounts {
                    (Text("Low ").foregroundStyle(Color.wamuMuted)
                        + Text(Money.format(low.value, showCents: false)).foregroundStyle(low.signal == .fine ? Color.wamuInk : low.signal.text).fontWeight(.semibold)
                        + Text(" \(low.date.formatted(.dateTime.weekday(.abbreviated).day()))").foregroundStyle(Color.wamuMuted))
                        .font(.system(size: 12))
                }
            }
            GeometryReader { proxy in
                let gap: CGFloat = 4
                let count = CGFloat(outlook.days.count)
                let width = max(2, (proxy.size.width - gap * (count - 1)) / count)
                HStack(alignment: .bottom, spacing: gap) {
                    ForEach(outlook.days) { day in
                        RoundedRectangle(cornerRadius: 2, style: .continuous)
                            .fill(day.color)
                            .frame(width: width, height: max(4, proxy.size.height * day.height))
                    }
                }
                .frame(maxHeight: .infinity, alignment: .bottom)
            }
            .frame(height: 60)
            .accessibilityHidden(true)
            HStack {
                Text("TODAY")
                Spacer()
                if let payday = outlook.payday {
                    Text("PAYDAY \(payday.formatted(.dateTime.weekday(.abbreviated).day()).uppercased())")
                    Spacer()
                }
                Text((outlook.days.last?.date ?? .now).formatted(.dateTime.weekday(.abbreviated).day()).uppercased())
            }
            .font(WamuFont.mono(10))
            .foregroundStyle(Color.wamuDim)
        }
        .emberCard(padding: 18)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(outlook.accessibilitySummary)
    }

    // MARK: - Alert

    private var sortedAlerts: [StoredAlert] {
        alerts.filter { $0.kind != .deposit }.sorted { lhs, rhs in
            if lhs.urgent != rhs.urgent { return lhs.urgent }
            if lhs.kind.priority != rhs.kind.priority { return lhs.kind.priority < rhs.kind.priority }
            return lhs.createdAt > rhs.createdAt
        }
    }

    private func alertRow(_ alert: StoredAlert, more: Int) -> some View {
        Button {
            sheet = .alerts
        } label: {
            HStack(spacing: 14) {
                Circle()
                    .fill(alert.urgent ? Color.wamuRed : Color.wamuGoldDot)
                    .frame(width: 8, height: 8)
                    .background(Circle().fill((alert.urgent ? Color.wamuRed : Color.wamuGoldDot).opacity(0.15)).frame(width: 16, height: 16))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(alert.title)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Color.wamuInk)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    Text(more > 0 ? "\(more) more to look at" : alert.body)
                        .font(.system(size: 12))
                        .foregroundStyle(Color.wamuMuted)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Color(hex: 0x84858C))
            }
            .emberCard(padding: 16)
        }
        .buttonStyle(.plain)
    }

    // MARK: - Month

    private var spentCard: some View {
        let calendar = Calendar.current
        let now = Date.now
        let ids = Set(accounts.map(\.id))
        let spentNow = Self.spent(txns, ids: ids, in: now, throughDay: nil)
        let lastMonth = calendar.date(byAdding: .month, value: -1, to: now) ?? now
        let spentLast = Self.spent(txns, ids: ids, in: lastMonth, throughDay: calendar.component(.day, from: now))
        let diff = spentNow - spentLast
        let lastName = lastMonth.formatted(.dateTime.month(.abbreviated))
        return Button { sheet = .insights } label: {
            MiniStat(title: "Spent in \(now.formatted(.dateTime.month(.wide)))",
                     value: hideAmounts ? "••••" : Money.format(spentNow, showCents: false),
                     caption: spentLast > 0 && !hideAmounts
                        ? (abs(diff) < 1 ? "Same as \(lastName)" : "\(Money.format(abs(diff), showCents: false)) \(diff < 0 ? "less" : "more") than \(lastName)")
                        : "This month so far")
        }
        .buttonStyle(.plain)
    }

    private var billsCard: some View {
        let subs = SubscriptionDetector().detect(in: txns.map(\.snapshot))
        let month = Calendar.current.dateInterval(of: .month, for: .now) ?? DateInterval(start: .now, duration: 30 * 86_400)
        let occurrences = BillSchedule.occurrences(of: subs, in: month)
        let left = occurrences.filter { !$0.isPaid && $0.date >= Calendar.current.startOfDay(for: .now) }
        let total = left.reduce(0) { $0 + $1.subscription.amount }
        return Button { selectTab(.plan) } label: {
            MiniStat(title: "Bills left",
                     value: hideAmounts ? "••••" : Money.format(total, showCents: false),
                     caption: occurrences.isEmpty ? "None found yet" : "\(left.count) of \(occurrences.count) still to pay")
        }
        .buttonStyle(.plain)
    }

    private var togetherCard: some View {
        _ = model.revision
        let balance = model.ledger().balance
        let partner = session.partnerName?.split(separator: " ").first.map(String.init) ?? "Partner"
        let line = abs(balance) < 0.005 ? "You're all square" : balance > 0 ? "\(partner) owes you" : "You owe \(partner)"
        return Button { sheet = .together } label: {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Together")
                        .font(.system(size: 12))
                        .foregroundStyle(Color.wamuMuted)
                    Text(line)
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(Color.wamuInk)
                }
                Spacer()
                if abs(balance) >= 0.005 {
                    Text(hideAmounts ? "••••" : Money.format(abs(balance)))
                        .font(WamuFont.serif(26))
                        .foregroundStyle(Color.wamuInk)
                }
            }
            .emberCard(padding: 16)
        }
        .buttonStyle(.plain)
    }

    /// Spending in the month containing `date`, optionally only up to a day of that month.
    static func spent(_ txns: [Txn], ids: Set<String>, in date: Date, throughDay: Int?) -> Double {
        let calendar = Calendar.current
        return txns.filter { txn in
            guard ids.contains(txn.accountId), txn.amount > 0 else { return false }
            guard txn.category != "Transfer", txn.category != "Loan Payments" else { return false }
            guard calendar.isDate(txn.date, equalTo: date, toGranularity: .month) else { return false }
            if let throughDay { return calendar.component(.day, from: txn.date) <= throughDay }
            return true
        }
        .reduce(0) { $0 + $1.amount }
    }
}

/// A small frosted tile: label, serif figure, one line of context.
private struct MiniStat: View {
    var title: String
    var value: String
    var caption: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 12))
                .foregroundStyle(Color.wamuMuted)
                .lineLimit(1)
            Text(value)
                .font(WamuFont.serif(30))
                .foregroundStyle(Color.wamuInk)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(caption)
                .font(.system(size: 12))
                .foregroundStyle(Color.wamuMuted)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(Color.white.opacity(0.55), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Color.white.opacity(0.9), lineWidth: 1))
        .accessibilityElement(children: .combine)
    }
}

/// The three signals. Colour appears only through these.
enum MoneySignal {
    case fine, watch, act

    var dot: Color {
        switch self {
        case .fine: return .wamuGreenDot
        case .watch: return .wamuGoldDot
        case .act: return .wamuRed
        }
    }

    var text: Color {
        switch self {
        case .fine: return .wamuGreen
        case .watch: return .wamuGold
        case .act: return .wamuRed
        }
    }

    var label: String {
        switch self {
        case .fine: return "On track"
        case .watch: return "Tight days ahead"
        case .act: return "Could go negative"
        }
    }
}

/// Every checking-type account added together, day by day, for the Home forecast bars.
struct ForecastOutlook {
    struct Day: Identifiable {
        var date: Date
        var balance: Double
        var height: Double
        var color: Color
        var id: Date { date }
    }

    var days: [Day] = []
    var payday: Date?
    var lowest: (value: Double, date: Date, signal: MoneySignal)?
    var signal: MoneySignal = .fine

    @MainActor
    init(accounts: [BankAccount], transactions: [Txn], session: Session, now: Date = .now) {
        let threshold = session.lowBalanceThreshold
        let forecasts = OverdraftForecaster(warningThreshold: threshold)
            .forecast(accounts: accounts.map { $0.snapshot(myId: session.myId) }, transactions: transactions.map(\.snapshot), now: now)
        guard !forecasts.isEmpty else { return }
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: now)
        let length = min(14, (forecasts.map(\.daily.count).min() ?? 0) + 1)
        guard length > 1 else { return }

        // Day 0 is today's balance; the forecaster's `daily` starts tomorrow.
        var totals = Array(repeating: 0.0, count: length)
        for forecast in forecasts {
            totals[0] += forecast.startingBalance
            for index in 1..<length { totals[index] += forecast.daily[index - 1] }
        }
        let firstPay = forecasts.flatMap(\.events).filter(\.isIncome).map(\.date).filter { $0 > start }.min()
        payday = firstPay
        let top = max(totals.max() ?? 1, 1)

        var worst: MoneySignal = .fine
        var lowIndex = 0
        for (index, total) in totals.enumerated() {
            guard let date = calendar.date(byAdding: .day, value: index, to: start) else { continue }
            let daySignal: MoneySignal = total < 0 ? .act : (total < threshold ? .watch : .fine)
            if daySignal == .act || (daySignal == .watch && worst == .fine) { worst = daySignal }
            if total < totals[lowIndex] { lowIndex = index }
            let afterPayday = firstPay.map { calendar.startOfDay(for: date) > calendar.startOfDay(for: $0) } ?? false
            let color: Color
            switch daySignal {
            case .act: color = .wamuRed
            case .watch: color = .wamuGoldDot
            case .fine: color = afterPayday ? .wamuSilver : Color(hex: 0x3A3B40)
            }
            days.append(Day(date: date, balance: total, height: max(0.06, min(1, total / top)), color: color))
        }
        signal = worst
        if let low = days.indices.contains(lowIndex) ? days[lowIndex] : nil {
            let lowSignal: MoneySignal = low.balance < 0 ? .act : (low.balance < threshold ? .watch : .fine)
            lowest = (low.balance, low.date, lowSignal)
        }
    }

    var accessibilitySummary: String {
        guard let lowest else { return "Checking forecast" }
        return "Checking forecast for \(days.count) days. Lowest \(Money.format(lowest.value)) on \(lowest.date.formatted(.dateTime.weekday(.wide).month().day())). \(signal.label)."
    }
}
