import Charts
import SwiftData
import SwiftUI
import WamuCore

enum AccountScope: Hashable {
    /// Your own accounts. Your partner never sees these unless you share one.
    case mine
    /// Accounts the two of you share. Only shown once the joint view is on.
    case shared
}

struct AccountsView: View {
    @Environment(AppModel.self) private var model
    @Environment(Session.self) private var session
    @Query(sort: \BankAccount.name) private var accounts: [BankAccount]
    @Query(filter: #Predicate<Txn> { $0.isRemoved == false }, sort: \Txn.date, order: .reverse) private var txns: [Txn]
    @State private var scope: AccountScope = .mine

    var body: some View {
        let household = Household(accounts: accounts, session: session)
        let showShared = session.jointEnabled && scope == .shared
        let visible = accounts.filter { showShared ? $0.isJoint : $0.ownerId == session.myId }
        let forecasts = OverdraftForecaster(warningThreshold: session.lowBalanceThreshold)
            .forecast(accounts: visible.map { $0.snapshot(myId: session.myId) }, transactions: txns.map(\.snapshot))
            .filter { $0.risk != .none }

        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    if session.jointEnabled {
                        WamuSegmented(options: [(AccountScope.mine, "Private"), (.shared, "Shared with \(household.partnerName)")], selection: $scope)
                    }

                    if !showShared {
                        PrivacyNote(text: session.jointEnabled
                                    ? "Only you can see this. \(household.partnerName) sees an account only if you share it."
                                    : "Only you can see your accounts. Turn on the joint view in Settings to share any of them.")
                    }

                    SilverCard {
                        HStack {
                            Text(showShared ? "Shared total" : "Your money")
                                .font(.system(size: 17, weight: .medium))
                                .foregroundStyle(Color.wamuSilverText)
                            Spacer()
                            DarkChip(text: showShared ? "SHARED" : "PRIVATE", symbol: showShared ? "person.2.fill" : "lock.fill")
                        }
                        Text(Money.format(visible.reduce(0) { $0 + $1.signedBalance }))
                            .font(.system(size: 46, weight: .bold).monospacedDigit())
                            .tracking(-1)
                            .lineLimit(1)
                            .minimumScaleFactor(0.5)
                        Text("\(visible.count) account\(visible.count == 1 ? "" : "s")")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Color.wamuSilverText)
                    }

                    ForEach(forecasts, id: \.accountId) { forecast in
                        ForecastCard(forecast: forecast)
                    }

                    if visible.isEmpty {
                        if showShared {
                            EmptyStateView(symbol: "person.2", title: "Nothing shared yet",
                                           message: "Open one of your accounts and turn on sharing. \(household.partnerName) can share theirs the same way.")
                        } else if session.mode == .live {
                            ConnectBankCard()
                        } else {
                            EmptyStateView(symbol: "building.columns", title: "No accounts", message: "Accounts you connect appear here.")
                        }
                    }

                    ForEach(groups(visible), id: \.title) { group in
                        VStack(alignment: .leading, spacing: 8) {
                            SectionHeader(title: group.title, trailing: Money.format(group.accounts.reduce(0) { $0 + $1.signedBalance }))
                            VStack(spacing: 0) {
                                ForEach(Array(group.accounts.enumerated()), id: \.element.id) { index, account in
                                    if index > 0 { Divider().overlay(Color.wamuLine).padding(.leading, 60) }
                                    NavigationLink {
                                        AccountDetailView(accountId: account.id)
                                    } label: {
                                        AccountRow(account: account, household: household)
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
            .navigationTitle("Accounts")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if session.mode == .live {
                    ToolbarItem(placement: .primaryAction) {
                        Button {
                            Task { await model.linkBank() }
                        } label: {
                            if model.isLinking { ProgressView() } else { Image(systemName: "plus") }
                        }
                        .accessibilityLabel("Link another bank")
                    }
                }
            }
        }
    }

    private struct AccountGroup {
        var title: String
        var accounts: [BankAccount]
    }

    private func groups(_ accounts: [BankAccount]) -> [AccountGroup] {
        let order: [(String, Set<AccountKind>)] = [
            ("Cash & Checking", [.checking]),
            ("Cards", [.credit]),
            ("Savings & Investments", [.savings, .investment]),
            ("Loans & Other", [.loan, .other]),
        ]
        return order.compactMap { title, kinds in
            let items = accounts.filter { kinds.contains($0.kind) }
            return items.isEmpty ? nil : AccountGroup(title: title, accounts: items)
        }
    }
}

/// "Only you can see this" banner on private screens.
struct PrivacyNote: View {
    var text: String

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "lock")
                .font(.system(size: 15, weight: .regular))
                .foregroundStyle(Color.wamuInk)
            Text(text)
                .font(.footnote)
                .foregroundStyle(Color.wamuInk.opacity(0.85))
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(14)
        .background(Color.wamuCard, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Color.wamuLine, lineWidth: 1))
    }
}

struct AccountRow: View {
    var account: BankAccount
    var household: Household

    var body: some View {
        let owner = account.ownership(myId: household.myId)
        HStack(spacing: 12) {
            ZStack(alignment: .bottomTrailing) {
                Text(String((account.institution ?? account.name).prefix(1)))
                    .font(.system(size: 18, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .background(InstitutionColor.color(for: account.institution ?? account.name), in: Circle())
                Circle()
                    .fill(household.color(owner))
                    .frame(width: 16, height: 16)
                    .overlay(Circle().stroke(Color.wamuCream, lineWidth: 2))
                    .offset(x: 3, y: 3)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(account.name)
                    .font(.body)
                    .foregroundStyle(Color.wamuInk)
                    .lineLimit(1)
                Text([account.institution, account.mask.map { "••\($0)" }].compactMap { $0 }.joined(separator: " "))
                    .font(.footnote)
                    .foregroundStyle(Color.wamuMuted)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 3) {
                Text(Money.format(account.signedBalance))
                    .font(WamuFont.number(16))
                    .foregroundStyle(account.signedBalance < 0 ? Color.wamuRed : Color.wamuInk)
                Text(account.isJoint ? "Shared" : (owner == .partner ? household.label(owner) : "Private"))
                    .font(.caption.weight(.medium))
                    .foregroundStyle(account.isJoint ? Color.wamuPartner : Color.wamuMuted)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2)
                    .background(account.isJoint ? Color.wamuPartner.opacity(0.08) : Color.wamuSection, in: Capsule())
            }
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(Color.wamuLine)
        }
        .padding(.vertical, 8)
        .frame(minHeight: 60)
        .contentShape(Rectangle())
    }
}

enum InstitutionColor {
    static func color(for name: String) -> Color {
        // Graphite shades only: banks are told apart by their initial, not by brand colour.
        let palette: [UInt32] = [0x16171A, 0x3A3B40, 0x5A5B62, 0x2A2B30, 0x46474D]
        let hash = name.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0x7FFF_FFFF }
        return Color(hex: palette[hash % palette.count])
    }
}

struct ForecastCard: View {
    var forecast: BalanceForecast

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: forecast.risk >= .high ? "exclamationmark.triangle.fill" : "gauge.with.dots.needle.33percent")
                    .foregroundStyle(forecast.risk >= .high ? Color.wamuRed : Color.wamuGold)
                Text(forecast.risk == .overdrawn ? "\(forecast.accountName) is overdrawn" : "\(forecast.accountName) may run low")
                    .font(.headline)
                    .foregroundStyle(Color.wamuInk)
            }
            Text("Lowest projected balance: \(Money.format(forecast.lowestBalance)) on \(forecast.lowestDate.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())).")
                .font(.subheadline)
                .foregroundStyle(Color.wamuMuted)
            ForecastChart(forecast: forecast)
                .frame(height: 90)
        }
        .wamuCard()
    }
}

struct ForecastChart: View {
    var forecast: BalanceForecast

    struct Point: Identifiable {
        var day: Date
        var balance: Double
        var id: Date { day }
    }

    private var points: [Point] {
        let start = Calendar.current.startOfDay(for: .now)
        var result = [Point(day: start, balance: forecast.startingBalance)]
        for (index, value) in forecast.daily.enumerated() {
            result.append(Point(day: Calendar.current.date(byAdding: .day, value: index + 1, to: start) ?? start, balance: value))
        }
        return result
    }

    var body: some View {
        Chart {
            ForEach(points) { point in
                AreaMark(x: .value("Day", point.day), y: .value("Balance", point.balance))
                    .foregroundStyle(Color.wamuRed.opacity(0.08))
                LineMark(x: .value("Day", point.day), y: .value("Balance", point.balance))
                    .foregroundStyle(Color.wamuRed)
                    .interpolationMethod(.monotone)
            }
            RuleMark(y: .value("Zero", 0))
                .foregroundStyle(Color.wamuMuted.opacity(0.6))
                .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
        }
        .chartXAxis {
            AxisMarks(values: .stride(by: .day, count: 7)) { _ in
                AxisValueLabel(format: .dateTime.month(.abbreviated).day())
            }
        }
        .chartYAxis(.hidden)
        .accessibilityLabel("Projected balance for the next two weeks")
    }
}

struct AccountDetailView: View {
    let accountId: String

    @Environment(AppModel.self) private var model
    @Environment(Session.self) private var session
    @Query private var matches: [BankAccount]
    @Query(sort: \BankAccount.name) private var accounts: [BankAccount]
    @Query private var txns: [Txn]

    init(accountId: String) {
        self.accountId = accountId
        _matches = Query(filter: #Predicate<BankAccount> { $0.id == accountId })
        _txns = Query(filter: #Predicate<Txn> { $0.accountId == accountId && $0.isRemoved == false }, sort: \Txn.date, order: .reverse)
    }

    var body: some View {
        let household = Household(accounts: accounts, session: session)
        List {
            if let account = matches.first {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(account.institution ?? "Account")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Color.wamuMuted)
                        Text(Money.format(account.signedBalance))
                            .font(WamuFont.display(36, weight: .bold))
                            .foregroundStyle(Color.wamuInk)
                        if let available = account.availableBalance, account.kind != .investment {
                            Text("\(Money.format(available)) available")
                                .font(.subheadline)
                                .foregroundStyle(Color.wamuMuted)
                        }
                    }
                    .padding(.vertical, 6)
                }
                if account.ownerId == session.myId {
                    Section {
                        Toggle(isOn: Binding(get: { account.shareRequested }, set: { value in Task { await model.setJoint(value, account: account) } })) {
                            Text("Share with \(household.partnerName)").font(.body.weight(.medium))
                        }
                        .tint(.wamuInk)
                        .disabled(!session.jointEnabled)
                        .frame(minHeight: Metrics.minTouch)
                    } footer: {
                        Text(sharingFooter(account, partner: household.partnerName))
                    }
                }
                if account.kind.isSpendingCash,
                   let forecast = OverdraftForecaster(warningThreshold: session.lowBalanceThreshold).forecast(accounts: [account.snapshot(myId: session.myId)], transactions: txns.map(\.snapshot)).first {
                    Section("Next 14 days") {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Lowest: \(Money.format(forecast.lowestBalance)) on \(DayFormat.short(forecast.lowestDate))")
                                .font(.subheadline.weight(.semibold))
                            ForecastChart(forecast: forecast).frame(height: 110)
                        }
                        .padding(.vertical, 6)
                    }
                }
                Section("Transactions") {
                    if txns.isEmpty {
                        Text("No transactions yet.").foregroundStyle(Color.wamuMuted)
                    }
                    ForEach(txns.prefix(200)) { txn in
                        NavigationLink {
                            ThreadView(transactionId: txn.id)
                        } label: {
                            TransactionRow(txn: txn, household: household)
                        }
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Color.wamuCream.ignoresSafeArea())
        .navigationTitle(matches.first?.name ?? "Account")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func sharingFooter(_ account: BankAccount, partner: String) -> String {
        if !session.jointEnabled {
            return "Private. Turn on the joint view in Settings to share accounts with \(partner)."
        }
        if account.isJoint {
            return "\(partner) can see this account, its balance and its transactions."
        }
        if account.shareRequested {
            return "Shared once \(partner) turns on the joint view too."
        }
        return "Off: \(partner) can't see this account, its balance or its transactions."
    }
}
