import SwiftData
import SwiftUI
import WamuCore

/// The main screen: just your own money, tied to your profile. Shared money lives in Together.
struct MeView: View {
    var selectTab: (AppTab) -> Void

    @Environment(AppModel.self) private var model
    @Environment(Session.self) private var session
    @Query(sort: \BankAccount.name) private var accounts: [BankAccount]
    @Query(filter: #Predicate<Txn> { $0.isRemoved == false }, sort: \Txn.date, order: .reverse) private var txns: [Txn]
    @Query(filter: #Predicate<StoredAlert> { $0.isDismissed == false }, sort: \StoredAlert.createdAt, order: .reverse) private var alerts: [StoredAlert]
    @Query private var people: [Person]
    @AppStorage("wamu.hideAmounts") private var hideAmounts = false
    @State private var path = NavigationPath()
    @State private var showSettings = false
    @State private var showAlerts = false
    @State private var showProfile = false
    @State private var showAllAccounts = false

    var body: some View {
        let household = Household(accounts: accounts, session: session)
        let mine = accounts.filter { $0.ownership(myId: session.myId) == .mine }
        let summary = PersonalSummary(accounts: mine, transactions: txns, session: session)
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    header(household: household)
                    if session.mode == .live && accounts.isEmpty {
                        ConnectBankCard()
                    }
                    if session.mode == .live, session.partnerName == nil, let code = session.inviteCode {
                        InvitePartnerCard(code: code)
                    }
                    moneyCard(summary: summary, household: household, accountCount: mine.count)
                    if let line = summary.forecastLine {
                        forecastRow(line)
                    }
                    if !sortedAlerts.isEmpty {
                        alertsSection
                    }
                    accountsSection(mine)
                    togetherCard(household: household)
                }
                .padding(.horizontal, Metrics.pagePadding)
                .padding(.top, 8)
                .padding(.bottom, 32)
            }
            .background(Color.wamuCream.ignoresSafeArea())
            .refreshable { await model.refresh() }
            .navigationDestination(for: String.self) { id in
                ThreadView(transactionId: id)
            }
            .toolbar(.hidden, for: .navigationBar)
            .sheet(isPresented: $showSettings) { SettingsView() }
            .sheet(isPresented: $showProfile) { ProfileView() }
            .sheet(isPresented: $showAllAccounts) {
                AccountsView().presentationDragIndicator(.visible)
            }
            .sheet(isPresented: $showAlerts) {
                AlertsSheet(onOpen: { id in
                    showAlerts = false
                    path.append(id)
                })
            }
        }
    }

    private var myPerson: Person? { people.first(where: \.isMe) }

    private var sortedAlerts: [StoredAlert] {
        alerts.sorted { lhs, rhs in
            if lhs.urgent != rhs.urgent { return lhs.urgent }
            if lhs.kind.priority != rhs.kind.priority { return lhs.kind.priority < rhs.kind.priority }
            return lhs.createdAt > rhs.createdAt
        }
    }

    private var greeting: String {
        switch Calendar.current.component(.hour, from: .now) {
        case 5..<12: return "Good morning"
        case 12..<17: return "Good afternoon"
        default: return "Good evening"
        }
    }

    private func money(_ value: Double, cents: Bool = true) -> String {
        hideAmounts ? "••••" : Money.format(value, showCents: cents)
    }

    // MARK: Sections

    private func header(household: Household) -> some View {
        HStack(spacing: 12) {
            Button { showProfile = true } label: {
                PersonAvatar(name: session.myName, photo: myPerson?.avatarData, color: household.colors.mine,
                             softColor: household.colors.mineSoft, size: 48)
            }
            .accessibilityLabel("Your profile")
            VStack(alignment: .leading, spacing: 1) {
                Text("\(greeting), \(session.greetingName)")
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(Color.wamuMuted)
                Text("Your money")
                    .font(WamuFont.display(26, weight: .heavy))
                    .foregroundStyle(Color.wamuInk)
            }
            Spacer()
            CircleIconButton(symbol: "bell", label: "Alerts, \(alerts.count)", badge: !alerts.isEmpty) { showAlerts = true }
            CircleIconButton(symbol: "gearshape", label: "Settings") { showSettings = true }
        }
        .padding(.top, 4)
    }

    private func moneyCard(summary: PersonalSummary, household: Household, accountCount: Int) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Just yours · \(accountCount) \(accountCount == 1 ? "account" : "accounts")")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Color.wamuMuted)
            Text(money(summary.total))
                .font(.system(size: 40, weight: .heavy).monospacedDigit())
                .foregroundStyle(Color.wamuInk)
                .minimumScaleFactor(0.6)
                .lineLimit(1)
                .contentTransition(.numericText())
            HStack(spacing: 10) {
                StatTileSmall(title: "Safe to spend", value: money(summary.safeToSpend),
                              caption: summary.nextPayday.map { "until payday, \(DayFormat.weekdayShort($0))" } ?? "after upcoming bills",
                              titleColor: .wamuMuted, background: .wamuCream)
                StatTileSmall(title: "You spent", value: money(summary.spentThisMonth),
                              caption: "in \(Date.now.formatted(.dateTime.month(.wide))) so far",
                              titleColor: household.colors.mine, background: household.colors.mineSoft)
            }
        }
        .wamuCard(padding: 18)
    }

    private func forecastRow(_ line: PersonalSummary.ForecastLine) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: line.isWarning ? "exclamationmark.triangle.fill" : "checkmark.circle")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(line.isWarning ? Color.wamuRed : Color.wamuGreen)
            Text(line.text)
                .font(.subheadline)
                .foregroundStyle(Color.wamuInk)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .wamuCard(padding: 14)
    }

    private var alertsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Alerts").font(.headline).foregroundStyle(Color.wamuInk)
                Spacer()
                Button("See all") { showAlerts = true }
                    .font(.subheadline.weight(.semibold))
                    .frame(minHeight: Metrics.minTouch)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(sortedAlerts.prefix(6)) { alert in
                        AlertCard(alert: alert, onOpen: {
                            if let id = alert.transactionId {
                                path.append(id)
                            } else if alert.kind == .upcomingBill || alert.kind == .priceIncrease || alert.kind == .newSubscription {
                                selectTab(.bills)
                            } else {
                                showAllAccounts = true
                            }
                        }, onDismiss: { model.dismiss(alert) })
                        .frame(width: 280)
                    }
                }
                .padding(.vertical, 2)
            }
            .scrollClipDisabled()
        }
    }

    private func accountsSection(_ mine: [BankAccount]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Your accounts").font(.headline).foregroundStyle(Color.wamuInk)
                Spacer()
                Button(hideAmounts ? "Show amounts" : "Hide amounts") {
                    withAnimation { hideAmounts.toggle() }
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color.wamuLink)
                .frame(minHeight: Metrics.minTouch)
            }
            VStack(spacing: 0) {
                if mine.isEmpty {
                    Text(session.mode == .live ? "Connect a bank to see your own accounts here." : "No personal accounts yet.")
                        .font(.subheadline)
                        .foregroundStyle(Color.wamuMuted)
                        .frame(maxWidth: .infinity, minHeight: 64)
                }
                ForEach(Array(mine.enumerated()), id: \.element.id) { index, account in
                    if index > 0 { Divider().overlay(Color.wamuLine) }
                    PersonalAccountRow(account: account, amount: money(account.signedBalance))
                }
            }
            .padding(.horizontal, 16)
            .background(Color.wamuCard, in: RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous).stroke(Color.wamuLine, lineWidth: 1))
            Button { showAllAccounts = true } label: {
                Text("See all household accounts")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.wamuLink)
                    .frame(maxWidth: .infinity, minHeight: Metrics.minTouch)
            }
        }
    }

    private func togetherCard(household: Household) -> some View {
        let balance = model.ledger().balance
        let partner = session.partnerName?.split(separator: " ").first.map(String.init) ?? "your partner"
        let partnerPerson = people.first { !$0.isMe }
        return Button { selectTab(.together) } label: {
            HStack(spacing: 12) {
                HStack(spacing: -10) {
                    PersonAvatar(name: session.myName, photo: myPerson?.avatarData, color: household.colors.mine, softColor: household.colors.mineSoft, size: 36)
                    PersonAvatar(name: session.partnerName ?? "Partner", photo: partnerPerson?.avatarData, color: household.colors.partner, softColor: household.colors.partnerSoft, size: 36)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("Together with \(partner)")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.wamuMuted)
                    if abs(balance) < 0.005 {
                        Text("You're all square").font(.subheadline.weight(.bold)).foregroundStyle(Color.wamuInk)
                    } else if balance > 0 {
                        (Text("\(partner) owes you ") + Text(Money.format(balance)).foregroundColor(household.colors.mine))
                            .font(.subheadline.weight(.bold)).foregroundStyle(Color.wamuInk)
                    } else {
                        (Text("You owe \(partner) ") + Text(Money.format(-balance)).foregroundColor(household.colors.partner))
                            .font(.subheadline.weight(.bold)).foregroundStyle(Color.wamuInk)
                    }
                }
                Spacer()
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Color.wamuMuted)
            }
            .frame(minHeight: Metrics.minTouch)
            .wamuCard(padding: 14)
        }
        .buttonStyle(.plain)
    }
}

/// Totals for the accounts that are only yours.
struct PersonalSummary {
    struct ForecastLine {
        var text: String
        var isWarning: Bool
    }

    var total: Double
    var safeToSpend: Double
    var spentThisMonth: Double
    var nextPayday: Date?
    var forecastLine: ForecastLine?

    @MainActor
    init(accounts: [BankAccount], transactions: [Txn], session: Session, now: Date = .now) {
        let ids = Set(accounts.map(\.id))
        total = accounts.filter { $0.kind != .investment }.reduce(0) { $0 + $1.signedBalance }
        let calendar = Calendar.current
        spentThisMonth = transactions
            .filter { ids.contains($0.accountId) && $0.amount > 0 && calendar.isDate($0.date, equalTo: now, toGranularity: .month) }
            .filter { $0.category != "Transfer" && $0.category != "Loan Payments" }
            .reduce(0) { $0 + $1.amount }

        let threshold = session.lowBalanceThreshold
        let forecasts = OverdraftForecaster(warningThreshold: threshold)
            .forecast(accounts: accounts.map { $0.snapshot(myId: session.myId) },
                      transactions: transactions.filter { ids.contains($0.accountId) }.map(\.snapshot), now: now)
        let payday = forecasts.flatMap(\.events).filter(\.isIncome).map(\.date).min()
        nextPayday = payday
        let start = calendar.startOfDay(for: now)
        var safe = 0.0
        for forecast in forecasts {
            // Lowest projected balance before the next paycheck lands, minus the cushion you asked for.
            let days = payday.flatMap { calendar.dateComponents([.day], from: start, to: calendar.startOfDay(for: $0)).day } ?? forecast.daily.count
            let window = forecast.daily.prefix(max(0, days - 1))
            let lowest = min(forecast.startingBalance, window.min() ?? forecast.startingBalance)
            safe += max(0, lowest - threshold)
        }
        safeToSpend = safe

        if let worst = forecasts.min(by: { $0.lowestBalance < $1.lowestBalance }) {
            let cushion = Money.format(threshold, showCents: false)
            if worst.risk == .none {
                let end = calendar.date(byAdding: .day, value: forecasts.first?.daily.count ?? 14, to: start) ?? now
                forecastLine = ForecastLine(text: "\(worst.accountName) stays above \(cushion) through \(DayFormat.weekdayShort(end)).", isWarning: false)
            } else {
                forecastLine = ForecastLine(text: "\(worst.accountName) could dip to \(Money.format(worst.lowestBalance)) by \(DayFormat.weekdayShort(worst.lowestDate)).", isWarning: true)
            }
        }
    }
}

private struct PersonalAccountRow: View {
    var account: BankAccount
    var amount: String

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 38, height: 38)
                .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            VStack(alignment: .leading, spacing: 1) {
                Text(account.name).font(.subheadline.weight(.semibold)).foregroundStyle(Color.wamuInk)
                Text([account.institution, account.mask.map { "••\($0)" }].compactMap { $0 }.joined(separator: " "))
                    .font(.caption)
                    .foregroundStyle(Color.wamuMuted)
            }
            Spacer()
            Text(amount)
                .font(.subheadline.weight(.bold).monospacedDigit())
                .foregroundStyle(account.signedBalance < 0 ? Color.wamuRed : Color.wamuInk)
        }
        .frame(minHeight: 64)
        .accessibilityElement(children: .combine)
    }

    private var symbol: String {
        switch account.kind {
        case .checking: return "building.columns"
        case .savings: return "banknote"
        case .credit: return "creditcard"
        case .investment: return "chart.line.uptrend.xyaxis"
        case .loan: return "house"
        case .other: return "square.grid.2x2"
        }
    }

    private var tint: Color {
        switch account.kind {
        case .checking: return .wamuLink
        case .savings: return .wamuGreen
        case .credit, .loan: return .wamuInk
        default: return .wamuMuted
        }
    }
}

private struct StatTileSmall: View {
    var title: String
    var value: String
    var caption: String
    var titleColor: Color
    var background: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption.weight(.bold)).foregroundStyle(titleColor)
            Text(value).font(.headline.monospacedDigit()).foregroundStyle(Color.wamuInk).lineLimit(1).minimumScaleFactor(0.7)
            Text(caption).font(.caption2).foregroundStyle(Color.wamuMuted).lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(background, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

/// A 44 pt round outline button with an SF Symbol, like the close button on Plaid's sheets.
struct CircleIconButton: View {
    var symbol: String
    var label: String
    var badge = false
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(Color.wamuNavy)
                .frame(width: Metrics.minTouch, height: Metrics.minTouch)
                .background(Color.wamuCard, in: Circle())
                .overlay(Circle().stroke(Color.wamuLine, lineWidth: 1))
                .overlay(alignment: .topTrailing) {
                    if badge {
                        Circle().fill(Color.wamuRed).frame(width: 9, height: 9).offset(x: -9, y: 9)
                    }
                }
        }
        .accessibilityLabel(label)
    }
}

struct AlertCard: View {
    var alert: StoredAlert
    var onOpen: () -> Void
    var onDismiss: () -> Void

    var body: some View {
        Button(action: onOpen) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top) {
                    Image(systemName: alert.symbol)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(alert.urgent ? .white : alert.tint)
                        .frame(width: 36, height: 36)
                        .background(alert.urgent ? Color.white.opacity(0.2) : alert.tintSoft, in: Circle())
                    Spacer()
                    Button(action: onDismiss) {
                        Image(systemName: "xmark")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(alert.urgent ? .white.opacity(0.8) : Color.wamuMuted)
                            .frame(width: Metrics.minTouch, height: Metrics.minTouch, alignment: .topTrailing)
                    }
                    .accessibilityLabel("Dismiss alert")
                }
                Text(alert.title)
                    .font(.headline)
                    .foregroundStyle(alert.urgent ? .white : Color.wamuInk)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                Text(alert.body)
                    .font(.subheadline)
                    .foregroundStyle(alert.urgent ? .white.opacity(0.9) : Color.wamuMuted)
                    .lineLimit(4)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                if alert.isAIWritten {
                    Label("Explained by AI from your forecast", systemImage: "sparkles")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(alert.urgent ? .white.opacity(0.8) : Color.wamuMuted)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, minHeight: 170, alignment: .topLeading)
            .background(alert.urgent ? AnyShapeStyle(LinearGradient(colors: [Color.wamuRed, Color.wamuRedDeep], startPoint: .topLeading, endPoint: .bottomTrailing)) : AnyShapeStyle(Color.wamuCard),
                        in: RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous))
            .shadow(color: Color.wamuInk.opacity(0.06), radius: 10, x: 0, y: 4)
        }
        .buttonStyle(.plain)
    }
}

struct AlertsSheet: View {
    var onOpen: (String) -> Void
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Query(filter: #Predicate<StoredAlert> { $0.isDismissed == false }, sort: \StoredAlert.createdAt, order: .reverse) private var alerts: [StoredAlert]

    var body: some View {
        NavigationStack {
            List {
                if alerts.isEmpty {
                    EmptyStateView(symbol: "checkmark.seal.fill", title: "All clear", message: "We'll let you know about overdraft risks, odd charges and bills coming up.")
                        .listRowBackground(Color.clear)
                }
                ForEach(alerts) { alert in
                    Button {
                        if let id = alert.transactionId { onOpen(id) }
                    } label: {
                        HStack(alignment: .top, spacing: 12) {
                            Image(systemName: alert.symbol)
                                .foregroundStyle(alert.urgent ? Color.white : alert.tint)
                                .frame(width: 36, height: 36)
                                .background(alert.urgent ? Color.wamuRed : alert.tintSoft, in: Circle())
                            VStack(alignment: .leading, spacing: 4) {
                                Text(alert.title).font(.headline).foregroundStyle(Color.wamuInk)
                                Text(alert.body).font(.subheadline).foregroundStyle(Color.wamuMuted)
                                Text(alert.createdAt.formatted(.relative(presentation: .named)))
                                    .font(.caption)
                                    .foregroundStyle(Color.wamuMuted)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                    .swipeActions {
                        Button("Dismiss") { model.dismiss(alert) }.tint(.wamuMuted)
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Color.wamuCream)
            .navigationTitle("Alerts")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }
}

struct ConnectBankCard: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Image(systemName: "building.columns.circle.fill")
                .font(.system(size: 40))
                .foregroundStyle(Color.wamuRed)
            Text("Connect your bank")
                .font(WamuFont.display(24, weight: .bold))
                .foregroundStyle(Color.wamuInk)
            Text("WAMU uses Plaid to securely read balances and transactions. Your bank login goes straight to Plaid and never touches this phone or our server.")
                .font(.subheadline)
                .foregroundStyle(Color.wamuMuted)
            Button {
                Task { await model.linkBank() }
            } label: {
                if model.isLinking {
                    ProgressView().tint(.white)
                } else {
                    Label("Connect with Plaid", systemImage: "lock.fill")
                }
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(model.isLinking)
        }
        .wamuCard(padding: 20)
    }
}

struct InvitePartnerCard: View {
    var code: String

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Invite your partner")
                .font(WamuFont.display(22, weight: .bold))
                .foregroundStyle(Color.wamuInk)
            Text("They install WAMU, choose \"Join my partner\" and enter this code.")
                .font(.subheadline)
                .foregroundStyle(Color.wamuMuted)
            HStack {
                Text(code)
                    .font(.system(size: 30, weight: .bold, design: .monospaced))
                    .tracking(4)
                    .foregroundStyle(Color.wamuRed)
                    .textSelection(.enabled)
                Spacer()
                ShareLink(item: "Join me on WAMU so we can manage money together. Our household code is \(code).") {
                    Label("Share", systemImage: "square.and.arrow.up")
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 14)
                        .frame(minHeight: Metrics.minTouch)
                        .background(Color.wamuRedSoft, in: Capsule())
                }
            }
        }
        .wamuCard(padding: 20)
    }
}
