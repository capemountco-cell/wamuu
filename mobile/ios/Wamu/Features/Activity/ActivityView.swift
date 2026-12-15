import SwiftData
import SwiftUI
import WamuCore

/// Whose transactions to show, when every account is listed together.
enum ActivityOwner: String, CaseIterable, Identifiable {
    case everyone, mine, partner
    var id: String { rawValue }
}

/// Narrower views, offered from the filter menu.
enum ActivityFilter: String, CaseIterable, Identifiable {
    case all = "All"
    case toReview = "To review"
    case flagged = "Flagged"
    case threads = "With notes"

    var id: String { rawValue }
}

/// One cash account's history read backwards from today's balance: the balance each posted
/// transaction left behind, and the balance at the end of each recent day.
struct AccountLedger {
    var balanceAfter: [String: Double] = [:]
    /// End-of-day balances, oldest first; the last one is today.
    var history: [Double] = []

    @MainActor
    init(account: BankAccount, transactions: [Txn], days: Int = 14, now: Date = .now) {
        let posted = transactions.filter { $0.accountId == account.id && !$0.pending }.sorted { $0.date > $1.date }
        var running = account.currentBalance
        for txn in posted {
            balanceAfter[txn.id] = running
            // Plaid amounts are positive for money out, so the balance before was higher.
            running += txn.amount
        }
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: now)
        for offset in stride(from: days - 1, through: 0, by: -1) {
            guard let dayStart = calendar.date(byAdding: .day, value: -offset, to: today),
                  let dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart) else { continue }
            let later = posted.filter { $0.date >= dayEnd }.reduce(0) { $0 + $1.amount }
            history.append(account.currentBalance + later)
        }
        // End the chart on the live balance the card shows, not the ledger balance.
        if !history.isEmpty { history[history.count - 1] = account.signedBalance }
    }
}

struct ActivityView: View {
    @Environment(AppModel.self) private var model
    @Environment(Session.self) private var session
    @Query(sort: \BankAccount.name) private var accounts: [BankAccount]
    @Query(filter: #Predicate<Txn> { $0.isRemoved == false }, sort: \Txn.date, order: .reverse) private var txns: [Txn]
    @Query(filter: #Predicate<StoredAlert> { $0.isDismissed == false }) private var alerts: [StoredAlert]
    @AppStorage("wamu.activityAccount") private var chosenAccountId = ""
    @AppStorage("wamu.hideAmounts") private var hideAmounts = false
    @State private var owner: ActivityOwner = .everyone
    @State private var filter: ActivityFilter = .all
    @State private var search = ""
    @State private var isSearching = false
    @State private var path = NavigationPath()

    static let allAccounts = "all"

    var body: some View {
        let household = Household(accounts: accounts, session: session)
        let flags = TransactionFlag.index(alerts)
        let cash = cashAccounts
        let account = selectedAccount(in: cash)
        let ledger = account.map { AccountLedger(account: $0, transactions: txns) }
        let summary = PersonalSummary(accounts: accounts, transactions: txns, session: session)
        let visible = filtered(household: household, flagged: Set(flags.keys), account: account)
        let groups = Dictionary(grouping: visible) { Calendar.current.startOfDay(for: $0.date) }
        let days = groups.keys.sorted(by: >)

        NavigationStack(path: $path) {
            List {
                Section {
                    header(household: household, flagged: flags.count, cash: cash, account: account, ledger: ledger, summary: summary)
                        .listRowInsets(EdgeInsets(top: 4, leading: 22, bottom: 8, trailing: 22))
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                }

                if visible.isEmpty {
                    EmptyStateView(symbol: "tray", title: "Nothing here", message: emptyMessage)
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                }

                ForEach(days, id: \.self) { day in
                    let items = groups[day] ?? []
                    Section {
                        ForEach(items) { txn in
                            let isFirst = txn.id == items.first?.id
                            let isLast = txn.id == items.last?.id
                            NavigationLink(value: txn.id) {
                                TransactionRow(txn: txn, household: household, flag: flags[txn.id],
                                               showOwner: session.jointEnabled, balanceAfter: hideAmounts ? nil : ledger?.balanceAfter[txn.id])
                            }
                            .listRowInsets(EdgeInsets(top: 6, leading: 36, bottom: isLast ? 16 : 6, trailing: 32))
                            .listRowBackground(CardRowBackground(isFirst: isFirst, isLast: isLast))
                            .listRowSeparator(.hidden)
                            .swipeActions(edge: .leading, allowsFullSwipe: true) {
                                Button {
                                    path.append(txn.id)
                                } label: {
                                    Label("Note", systemImage: "text.bubble")
                                }
                                .tint(.wamuBlue)
                            }
                            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                Button {
                                    Task { await model.setReviewed(!txn.reviewed, txn: txn) }
                                } label: {
                                    Label(txn.reviewed ? "Unreview" : "Reviewed", systemImage: txn.reviewed ? "arrow.uturn.backward.circle" : "checkmark.circle")
                                }
                                .tint(FlatIcon.Ink.mint)
                            }
                        }
                    } header: {
                        DayDivider(title: day > Date.now ? "Upcoming" : (items.allSatisfy(\.pending) ? "Pending" : DayFormat.header(day)),
                                   emphasized: day <= Date.now && !items.allSatisfy(\.pending) && Calendar.current.isDateInToday(day))
                            .textCase(nil)
                            .listRowInsets(EdgeInsets(top: 0, leading: 22, bottom: 0, trailing: 22))
                    }
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(WamuPage())
            .refreshable { await model.refresh(live: true) }
            .toolbar(.hidden, for: .navigationBar)
            .reportsNavigationDepth(path.count)
            .navigationDestination(for: String.self) { id in
                ThreadView(transactionId: id)
            }
            .safeAreaInset(edge: .bottom) { Color.clear.frame(height: FloatingTabBar.reservedHeight) }
        }
    }

    // MARK: - Accounts

    /// Checking and savings: the accounts a running balance makes sense for.
    private var cashAccounts: [BankAccount] {
        let myId = session.myId
        return accounts.filter { $0.kind == .checking || $0.kind == .savings }
            .sorted { lhs, rhs in
                // Shared checking first, then yours, then the rest.
                func rank(_ account: BankAccount) -> Int {
                    if account.kind != .checking { return 3 }
                    if account.isJoint { return 0 }
                    return account.ownerId == myId ? 1 : 2
                }
                return rank(lhs) == rank(rhs) ? lhs.name < rhs.name : rank(lhs) < rank(rhs)
            }
    }

    private func selectedAccount(in cash: [BankAccount]) -> BankAccount? {
        if chosenAccountId == Self.allAccounts { return nil }
        return cash.first { $0.id == chosenAccountId } ?? cash.first
    }

    // MARK: - Header

    private func header(household: Household, flagged: Int, cash: [BankAccount], account: BankAccount?, ledger: AccountLedger?,
                        summary: PersonalSummary) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center) {
                Text("Activity")
                    .font(WamuFont.hero(34))
                    .tracking(-0.6)
                    .foregroundStyle(Color.wamuInk)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Menu {
                    Picker("Show", selection: $filter) {
                        ForEach(ActivityFilter.allCases) { option in
                            Text(menuTitle(option, flagged: flagged)).tag(option)
                        }
                    }
                } label: {
                    Image(systemName: filter == .all ? "line.3.horizontal.decrease" : "line.3.horizontal.decrease.circle.fill")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(filter == .all ? Color.wamuInk : Color.wamuPink)
                        .frame(width: 46, height: 46)
                        .background(Circle().fill(Color.white))
                        .overlay(Circle().strokeBorder(Color.wamuEdge, lineWidth: 2))
                        .background(Circle().fill(Color.wamuEdge).offset(y: 3))
                }
                .accessibilityLabel("Filter")
                RoundIconButton(symbol: "magnifyingglass", label: "Search") {
                    withAnimation(.snappy) { isSearching.toggle() }
                    if !isSearching { search = "" }
                }
            }
            .padding(.top, 8)

            BalanceCard(cash: cash, account: account, ledger: ledger, summary: summary, hideAmounts: hideAmounts,
                        choose: { chosenAccountId = $0 })

            if isSearching {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(Color.wamuDim)
                    TextField("", text: $search, prompt: Text("Search merchants or categories").foregroundStyle(Color.wamuDim))
                        .font(.system(size: 16, weight: .semibold, design: .rounded))
                        .foregroundStyle(Color.wamuInk)
                        .autocorrectionDisabled()
                        .submitLabel(.search)
                    if !search.isEmpty {
                        Button { search = "" } label: {
                            Image(systemName: "xmark.circle.fill").foregroundStyle(Color.wamuDim)
                        }
                        .accessibilityLabel("Clear search")
                    }
                }
                .padding(.horizontal, 16)
                .frame(height: 50)
                .background(Color.white, in: Capsule())
                .overlay(Capsule().strokeBorder(Color.wamuEdge, lineWidth: 2))
            }

            if session.jointEnabled, account == nil {
                WamuSegmented(options: [(ActivityOwner.everyone, "Everyone"),
                                        (ActivityOwner.mine, household.myName),
                                        (ActivityOwner.partner, household.partnerName)],
                              selection: $owner)
            }

            if filter != .all {
                Button {
                    filter = .all
                } label: {
                    HStack(spacing: 6) {
                        Text(filter.rawValue)
                        Image(systemName: "xmark")
                            .font(.system(size: 10, weight: .semibold))
                    }
                    .font(.system(size: 14, weight: .heavy, design: .rounded))
                    .foregroundStyle(Color(hex: 0x9E1A3E))
                    .padding(.horizontal, 14)
                    .frame(height: 36)
                    .background(Color.wamuPinkSoft, in: Capsule())
                    .overlay(Capsule().strokeBorder(Color.wamuPink, lineWidth: 2))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear filter \(filter.rawValue)")
            }
        }
    }

    private func menuTitle(_ option: ActivityFilter, flagged: Int) -> String {
        switch option {
        case .all: return "All"
        case .toReview: return "To review (\(txns.filter { !$0.reviewed }.count))"
        case .flagged: return "Flagged (\(flagged))"
        case .threads: return "With notes (\(txns.filter { $0.messageCount > 0 }.count))"
        }
    }

    private var emptyMessage: String {
        switch filter {
        case .toReview: return "You're all caught up. Every transaction has been reviewed."
        case .flagged: return "No strange charges right now."
        case .threads: return "Swipe right on any transaction to leave a note on it."
        case .all: return search.isEmpty ? "Transactions will appear here." : "No transactions match \"\(search)\"."
        }
    }

    private func filtered(household: Household, flagged: Set<String>, account: BankAccount?) -> [Txn] {
        let query = search.trimmingCharacters(in: .whitespaces).lowercased()
        return txns.filter { txn -> Bool in
            if let account {
                if txn.accountId != account.id { return false }
            } else if session.jointEnabled {
                switch owner {
                case .everyone: break
                case .mine: if household.accountsById[txn.accountId]?.ownerId != household.myId { return false }
                case .partner: if household.accountsById[txn.accountId]?.ownerId == household.myId { return false }
                }
            }
            switch filter {
            case .all: break
            case .toReview: if txn.reviewed { return false }
            case .flagged: if !flagged.contains(txn.id) { return false }
            case .threads: if txn.messageCount == 0 { return false }
            }
            guard !query.isEmpty else { return true }
            return txn.merchant.lowercased().contains(query) || txn.category.lowercased().contains(query) || txn.rawName.lowercased().contains(query)
        }
    }
}

/// The top of Activity: which account, its balance right now, a two-week line, and safe to spend.
private struct BalanceCard: View {
    var cash: [BankAccount]
    var account: BankAccount?
    var ledger: AccountLedger?
    var summary: PersonalSummary
    var hideAmounts: Bool
    var choose: (String) -> Void

    @State private var drawn: CGFloat = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Menu {
                    Button("All cash accounts") { choose(ActivityView.allAccounts) }
                    ForEach(cash) { item in
                        Button(accountTitle(item)) { choose(item.id) }
                    }
                } label: {
                    HStack(spacing: 6) {
                        FlatIcon(kind: .wallet, size: 22)
                        Text(account.map { accountTitle($0) } ?? "All cash accounts")
                            .lineLimit(1)
                        Image(systemName: "chevron.down")
                            .font(.system(size: 11, weight: .heavy))
                            .foregroundStyle(Color.wamuMuted)
                    }
                    .font(.system(size: 14, weight: .heavy, design: .rounded))
                    .foregroundStyle(Color.wamuInk)
                    .padding(.leading, 6)
                    .padding(.trailing, 12)
                    .frame(height: 36)
                    .background(Color.wamuSection, in: Capsule())
                }
                .accessibilityLabel("Account")
                Spacer(minLength: 8)
                if let pending = pendingAmount, pending > 0.005, !hideAmounts {
                    Text("\(Money.format(pending)) pending")
                        .font(.system(size: 12, weight: .heavy, design: .rounded))
                        .foregroundStyle(Color(hex: 0x5A4E44))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(Color.wamuTileBeige, in: Capsule())
                }
            }
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("BALANCE NOW")
                        .font(.system(size: 13, weight: .heavy, design: .rounded))
                        .tracking(0.9)
                        .foregroundStyle(Color.wamuMuted)
                    amount(balance)
                        .contentTransition(.numericText())
                }
                Spacer(minLength: 8)
                if let history = ledger?.history, history.count > 1 {
                    Sparkline(values: history)
                        .trim(from: 0, to: drawn)
                        .stroke(Color.wamuGreen, style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                        .frame(width: 112, height: 44)
                        .overlay(alignment: .bottomTrailing) {
                            Circle().fill(Color.wamuGreen).frame(width: 8, height: 8)
                                .background(Circle().fill(Color.wamuGreen.opacity(0.18)).frame(width: 16, height: 16))
                                .offset(x: 4, y: Sparkline.lastPointOffset(values: history, height: 44))
                                .opacity(drawn > 0.95 ? 1 : 0)
                        }
                        .accessibilityHidden(true)
                }
            }
            .padding(.top, 8)
            let fine = summary.safeToSpend > 0
            HStack(spacing: 10) {
                Image(systemName: fine ? "checkmark" : "exclamationmark")
                    .font(.system(size: 14, weight: .black))
                    .foregroundStyle(fine ? Color.wamuGreen : Color.wamuGold)
                    .frame(width: 32, height: 32)
                    .background(Color.white, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                (Text("Safe to spend ")
                    + Text(hideAmounts ? "••••" : Money.format(summary.safeToSpend, showCents: false)).fontWeight(.black)
                    + Text(summary.nextPayday.map { " until \($0.formatted(.dateTime.weekday(.abbreviated)))" } ?? " after bills"))
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .foregroundStyle(fine ? Color(hex: 0x125C3E) : Color(hex: 0x6E4700))
                Spacer(minLength: 0)
            }
            .padding(10)
            .background(fine ? Color.wamuGreenSoft : Color.wamuGoldSoft, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .padding(.top, 10)
        }
        .padding(18)
        .background(ChunkySurface())
        .padding(.bottom, Metrics.edgeDepth)
        .onAppear {
            drawn = 0
            withAnimation(.easeOut(duration: 1.2).delay(0.15)) { drawn = 1 }
        }
    }

    private var balance: Double {
        // The live balance your bank shows: available funds, with pending charges already taken out.
        if let account { return account.signedBalance }
        return cash.reduce(0) { $0 + $1.signedBalance }
    }

    private var pendingAmount: Double? {
        if let account { return account.pendingAmount }
        return cash.reduce(0) { $0 + $1.pendingAmount }
    }

    private func accountTitle(_ account: BankAccount) -> String {
        if let mask = account.mask { return "\(account.name) ·· \(mask)" }
        return account.name
    }

    private func amount(_ value: Double) -> Text {
        if hideAmounts {
            return Text("••••").font(WamuFont.hero(40)).foregroundStyle(Color.wamuInk)
        }
        let full = Money.format(value)
        let parts = full.split(separator: ".", maxSplits: 1)
        let whole = Text(String(parts.first ?? Substring(full))).font(WamuFont.hero(40)).foregroundStyle(Color.wamuInk)
        guard parts.count == 2 else { return whole }
        return whole + Text("." + parts[1]).font(.system(size: 24, weight: .heavy, design: .rounded)).foregroundStyle(Color.wamuMuted)
    }
}

/// A smooth line through recent balances.
struct Sparkline: Shape {
    var values: [Double]

    func path(in rect: CGRect) -> Path {
        let points = Self.points(values, in: rect)
        return Path { path in
            guard let first = points.first else { return }
            path.move(to: first)
            for index in 1..<points.count {
                let previous = points[index - 1]
                let point = points[index]
                let midX = (previous.x + point.x) / 2
                path.addCurve(to: point, control1: CGPoint(x: midX, y: previous.y), control2: CGPoint(x: midX, y: point.y))
            }
        }
    }

    static func points(_ values: [Double], in rect: CGRect) -> [CGPoint] {
        guard values.count > 1, let low = values.min(), let high = values.max() else { return [] }
        let span = max(high - low, 1)
        let inset: CGFloat = 4
        return values.enumerated().map { index, value in
            let x = rect.minX + rect.width * CGFloat(index) / CGFloat(values.count - 1)
            let y = rect.minY + inset + (rect.height - inset * 2) * CGFloat(1 - (value - low) / span)
            return CGPoint(x: x, y: y)
        }
    }

    /// How far above the bottom edge the last point sits, as a y offset for an overlay.
    static func lastPointOffset(values: [Double], height: CGFloat) -> CGFloat {
        let last = points(values, in: CGRect(x: 0, y: 0, width: 1, height: height)).last?.y ?? height
        return last - height + 4
    }
}
