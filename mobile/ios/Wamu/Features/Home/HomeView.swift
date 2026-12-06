import SwiftData
import SwiftUI
import WamuCore

/// Today: the date, one sentence on what matters, safe to spend, the alerts worth acting on,
/// and the rest as short notes.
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
    @State private var appeared = false

    enum HomeSheet: String, Identifiable {
        case settings, accounts, insights, together
        var id: String { rawValue }
    }

    var body: some View {
        let summary = PersonalSummary(accounts: accounts, transactions: txns, session: session)
        let outlook = ForecastOutlook(accounts: accounts, transactions: txns, session: session)
        let ranked = rankedAlerts
        let important = Array(ranked.filter { $0.kind != .deposit }.prefix(3))
        let notes = ranked.filter { alert in !important.contains { $0.id == alert.id } }

        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    header
                        .rise(appeared, delay: 0)
                    Text(sentence(important: important.count, outlook: outlook))
                        .font(.system(size: 21, weight: .medium).italic())
                        .tracking(-0.2)
                        .foregroundStyle(Color(hex: 0x2A2B30))
                        .fixedSize(horizontal: false, vertical: true)
                        .rise(appeared, delay: 0.06)
                    if model.isSyncing {
                        HStack(spacing: 8) {
                            ProgressView().controlSize(.small).tint(Color.wamuMuted)
                            Text("Updating from your bank…")
                        }
                        .font(.system(size: 12))
                        .foregroundStyle(Color.wamuMuted)
                    }
                    if session.mode == .live && accounts.isEmpty {
                        ConnectBankCard()
                    } else {
                        safeCard(summary: summary, outlook: outlook)
                            .rise(appeared, delay: 0.12)
                        if !important.isEmpty {
                            (Text("Important ").foregroundStyle(Color.wamuInk) + Text("(\(important.count))").foregroundStyle(Color(hex: 0x9A9BA1)))
                                .font(.system(size: 15, weight: .semibold))
                                .padding(.top, 4)
                                .rise(appeared, delay: 0.18)
                            ForEach(Array(important.enumerated()), id: \.element.id) { index, alert in
                                importantCard(alert)
                                    .rise(appeared, delay: 0.24 + Double(index) * 0.06)
                            }
                        }
                        if !notes.isEmpty {
                            Text("Good to know")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(Color.wamuInk)
                                .padding(.top, 4)
                            VStack(alignment: .leading, spacing: 14) {
                                ForEach(notes.prefix(6)) { alert in
                                    noteRow(alert)
                                }
                            }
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
            .background(WamuPage())
            .refreshable { await model.refresh(live: true) }
            .toolbar(.hidden, for: .navigationBar)
            .reportsNavigationDepth(path.count)
            .navigationDestination(for: String.self) { id in
                ThreadView(transactionId: id)
            }
            .sheet(item: $sheet) { which in
                Group {
                    switch which {
                    case .settings: SettingsView()
                    case .accounts: AccountsTab()
                    case .insights: InsightsView()
                    case .together: TogetherView()
                    }
                }
                .presentationDragIndicator(.visible)
            }
            .onAppear { appeared = true }
        }
    }

    // MARK: - Header

    private var header: some View {
        let colors = Household.palette(session: session)
        let me = people.first(where: \.isMe)
        let partner = people.first { !$0.isMe }
        return HStack(spacing: 10) {
            Text(Date.now.formatted(.dateTime.weekday(.abbreviated).day()))
                .font(WamuFont.hero(34))
                .tracking(-1)
                .foregroundStyle(Color.wamuInk)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            RoundIconButton(symbol: "building.columns", label: "Accounts") { sheet = .accounts }
            Button { sheet = .settings } label: {
                HStack(spacing: -12) {
                    PersonAvatar(name: session.myName, photo: me?.avatarData, color: colors.mine, softColor: colors.mineSoft, size: 42)
                    if session.jointEnabled, let name = session.partnerName {
                        PersonAvatar(name: name, photo: partner?.avatarData, color: colors.partner, softColor: colors.partnerSoft, size: 42)
                    }
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Settings and profile")
        }
        .padding(.top, 8)
    }

    private func sentence(important: Int, outlook: ForecastOutlook) -> String {
        let hour = Calendar.current.component(.hour, from: .now)
        let hello = hour < 12 ? "Morning" : hour < 18 ? "Afternoon" : "Evening"
        let name = session.greetingName.isEmpty ? "" : " \(session.greetingName)"
        let what: String
        switch important {
        case 0: what = "Nothing needs you today."
        case 1: what = "One thing is worth a look."
        default: what = "\(important) things are worth a look."
        }
        let tail: String
        if let low = outlook.lowest, low.signal != .fine {
            tail = " Money gets tight on \(low.date.formatted(.dateTime.weekday(.wide)))."
        } else {
            tail = " Everything else is on track."
        }
        return "\(hello)\(name)! \(what)\(tail)"
    }

    // MARK: - Cards

    private func safeCard(summary: PersonalSummary, outlook: ForecastOutlook) -> some View {
        Button { selectTab(.activity) } label: {
            HStack(spacing: 12) {
                FlatIcon(kind: .coin, size: 40)
                    .bob()
                VStack(alignment: .leading, spacing: 1) {
                    Text(summary.nextPayday.map { "Safe to spend until \($0.formatted(.dateTime.weekday(.abbreviated)))" } ?? "Safe to spend after bills")
                        .font(.system(size: 12))
                        .foregroundStyle(Color.wamuMuted)
                    Text(hideAmounts ? "••••" : Money.format(summary.safeToSpend, showCents: false))
                        .font(WamuFont.hero(24))
                        .tracking(-0.5)
                        .foregroundStyle(Color.wamuInk)
                }
                Spacer(minLength: 8)
                Text(outlook.signal.label)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(outlook.signal.text)
                    .padding(.horizontal, 10)
                    .frame(height: 28)
                    .background(outlook.signal.soft, in: Capsule())
            }
            .padding(14)
            .background(Color.white, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .shadow(color: Color(hex: 0x283C5A).opacity(0.06), radius: 12, y: 8)
            .shadow(color: .black.opacity(0.04), radius: 1, y: 1)
        }
        .buttonStyle(.plain)
        .accessibilityHint("Opens Activity")
    }

    private var rankedAlerts: [StoredAlert] {
        alerts.sorted { lhs, rhs in
            if lhs.urgent != rhs.urgent { return lhs.urgent }
            if lhs.kind.priority != rhs.kind.priority { return lhs.kind.priority < rhs.kind.priority }
            return lhs.createdAt > rhs.createdAt
        }
    }

    static func icon(for kind: SmartAlertKind) -> FlatIcon.Kind {
        switch kind {
        case .overdraftRisk, .lowBalance: return .house
        case .duplicateCharge, .unusualCharge: return .starburst
        case .newSubscription, .priceIncrease: return .repeatArrows
        case .upcomingBill: return .bell
        case .deposit: return .banknote
        }
    }

    private func importantCard(_ alert: StoredAlert) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 10) {
                FlatIcon(kind: Self.icon(for: alert.kind), size: 26)
                Text(alert.title)
                    .font(.system(size: 16, weight: .semibold))
                    .tracking(-0.2)
                    .foregroundStyle(alert.urgent ? Color.wamuRed : Color.wamuInk)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text(alert.body)
                .font(.system(size: 14))
                .foregroundStyle(Color.wamuMuted)
                .lineLimit(3)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                if let id = alert.transactionId {
                    Button { path.append(id) } label: {
                        Text("Look at it")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 16)
                            .frame(height: 36)
                            .background(Color.wamuNavy, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
                Button {
                    withAnimation(.snappy) { model.dismiss(alert) }
                } label: {
                    Text("Got it")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(alert.transactionId == nil ? .white : Color.wamuInk)
                        .padding(.horizontal, 16)
                        .frame(height: 36)
                        .background(alert.transactionId == nil ? Color.wamuNavy : Color(hex: 0xF0F1F4), in: Capsule())
                }
                .buttonStyle(.plain)
                Spacer()
            }
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(Color.white, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .shadow(color: Color(hex: 0x283C5A).opacity(0.07), radius: 12, y: 8)
        .shadow(color: .black.opacity(0.04), radius: 1, y: 1)
        .transition(.asymmetric(insertion: .opacity, removal: .scale(scale: 0.9).combined(with: .opacity)))
    }

    private func noteRow(_ alert: StoredAlert) -> some View {
        Button {
            if let id = alert.transactionId { path.append(id) }
        } label: {
            HStack(alignment: .top, spacing: 10) {
                FlatIcon(kind: Self.icon(for: alert.kind), size: 20)
                    .padding(.top, 1)
                Text(alert.title)
                    .font(.system(size: 15))
                    .foregroundStyle(Color(hex: 0x2A2B30))
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
        }
        .buttonStyle(.plain)
    }

    private var togetherCard: some View {
        _ = model.revision
        let balance = model.ledger().balance
        let partner = session.partnerName?.split(separator: " ").first.map(String.init) ?? "Partner"
        let line = abs(balance) < 0.005 ? "You're all square" : balance > 0 ? "\(partner) owes you" : "You owe \(partner)"
        return Button { sheet = .together } label: {
            HStack(spacing: 12) {
                FlatIcon(kind: .split, size: 32)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Together")
                        .font(.system(size: 12))
                        .foregroundStyle(Color.wamuMuted)
                    Text(line)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Color.wamuInk)
                }
                Spacer()
                if abs(balance) >= 0.005 {
                    Text(hideAmounts ? "••••" : Money.format(abs(balance)))
                        .font(WamuFont.hero(22))
                        .foregroundStyle(Color.wamuInk)
                }
            }
            .emberCard(padding: 16)
        }
        .buttonStyle(.plain)
    }
}

extension View {
    /// Slides up and fades in once `shown` turns true, after `delay` seconds.
    func rise(_ shown: Bool, delay: Double) -> some View {
        opacity(shown ? 1 : 0)
            .offset(y: shown ? 0 : 14)
            .animation(.spring(response: 0.55, dampingFraction: 0.85).delay(delay), value: shown)
    }

    /// A slow, gentle bob, for the coin and other friendly icons.
    func bob() -> some View {
        modifier(BobModifier())
    }
}

private struct BobModifier: ViewModifier {
    @State private var up = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .offset(y: up ? -3 : 0)
            .rotationEffect(.degrees(up ? -4 : 0))
            .onAppear {
                guard !reduceMotion else { return }
                withAnimation(.easeInOut(duration: 1.6).repeatForever(autoreverses: true)) { up = true }
            }
    }
}

/// The three signals: green = fine, amber = worth a look, red = act now.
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

    var soft: Color {
        switch self {
        case .fine: return .wamuGreenSoft
        case .watch: return .wamuGoldSoft
        case .act: return .wamuRedSoft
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
            case .fine: color = afterPayday ? .wamuSilver : FlatIcon.Ink.skyDeep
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
