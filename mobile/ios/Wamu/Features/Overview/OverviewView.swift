import SwiftData
import SwiftUI
import WamuCore

/// First tab: available cash, what's safe to spend, bills coming up and where this month's money went.
struct OverviewView: View {
    var selectTab: (AppTab) -> Void

    @Environment(AppModel.self) private var model
    @Environment(Session.self) private var session
    @Query(sort: \BankAccount.name) private var accounts: [BankAccount]
    @Query(filter: #Predicate<Txn> { $0.isRemoved == false }, sort: \Txn.date, order: .reverse) private var txns: [Txn]
    @State private var path = NavigationPath()
    @State private var sheet: OverviewSheet?

    enum OverviewSheet: String, Identifiable {
        case settings, profile, bills, insights, together
        var id: String { rawValue }
    }

    var body: some View {
        let mine = accounts.filter { $0.ownership(myId: session.myId) == .mine }
        let summary = PersonalSummary(accounts: mine, transactions: txns, session: session)
        let ids = Set(mine.map(\.id))

        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    header
                    heading
                    statusLine
                    if mine.isEmpty {
                        ConnectBankCard()
                    } else {
                        availableCard(summary: summary, mine: mine)
                        HStack(spacing: 12) {
                            safeCard(summary: summary)
                            billsCard(ids: ids)
                        }
                        spentCard(ids: ids)
                        if let line = summary.forecastLine {
                            forecastCard(line)
                        }
                    }
                    shortcuts
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
            .background(Color.wamuCream.ignoresSafeArea())
            .refreshable { await model.refresh(live: true) }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: String.self) { id in
                ThreadView(transactionId: id)
            }
            .sheet(item: $sheet) { which in
                Group {
                    switch which {
                    case .settings: SettingsView()
                    case .profile: ProfileView()
                    case .bills: BillsView()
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
        HStack(spacing: 10) {
            EmberScreenLabel(symbol: "square.grid.2x2", title: "Overview")
            Spacer()
            Button { selectTab(.activity) } label: {
                Label("Search", systemImage: "magnifyingglass")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(Color.wamuMuted)
                    .padding(.horizontal, 14)
                    .frame(height: 38)
                    .background(Color.wamuCard, in: Capsule())
                    .overlay(Capsule().stroke(Color.wamuLine, lineWidth: 1))
            }
            .buttonStyle(.plain)
            Menu {
                Button { sheet = .profile } label: { Label("Profile", systemImage: "person.crop.circle") }
                Button { sheet = .settings } label: { Label("Settings", systemImage: "gearshape") }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Color.wamuInk)
                    .frame(width: 38, height: 38)
                    .background(Color.wamuCard, in: Circle())
                    .overlay(Circle().stroke(Color.wamuLine, lineWidth: 1))
            }
            .accessibilityLabel("More")
        }
        .padding(.top, 8)
    }

    private var heading: some View {
        EmberHeading(primary: Date.now.formatted(.dateTime.month(.wide)), secondary: Date.now.formatted(.dateTime.year()), size: 38)
            .padding(.top, 6)
    }

    @ViewBuilder
    private var statusLine: some View {
        if model.isSyncing {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small).tint(Color.wamuMuted)
                Text("Updating from your bank…")
            }
            .font(WamuFont.mono(12))
            .foregroundStyle(Color.wamuMuted)
        } else if let error = model.errorMessage {
            Text(error)
                .font(WamuFont.mono(12))
                .foregroundStyle(EmberPalette.red)
        }
    }

    // MARK: - Cards

    private func availableCard(summary: PersonalSummary, mine: [BankAccount]) -> some View {
        let primary = mine.first { $0.kind == .checking } ?? mine.first
        return HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Available now")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(Color.wamuMuted)
                Text(Money.format(summary.total))
                    .font(.system(size: 38, weight: .medium).monospacedDigit())
                    .foregroundStyle(Color.wamuInk)
                    .tracking(-1)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                if summary.pending > 0.005 {
                    Text("\(Money.format(summary.pending)) pending")
                        .font(WamuFont.mono(13, weight: .medium))
                        .foregroundStyle(EmberPalette.yellow)
                } else {
                    Text("nothing pending")
                        .font(WamuFont.mono(13))
                        .foregroundStyle(Color.wamuDim)
                }
            }
            Spacer(minLength: 8)
            EmberCardGraphic(mask: primary?.mask, institution: primary?.institution)
                .padding(.top, 14)
                .padding(.trailing, 4)
        }
        .emberCard(padding: 20)
        .accessibilityElement(children: .combine)
    }

    private func safeCard(summary: PersonalSummary) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Safe to spend")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(Color.wamuMuted)
            Text(Money.format(summary.safeToSpend, showCents: false))
                .font(.system(size: 28, weight: .medium).monospacedDigit())
                .foregroundStyle(Color.wamuInk)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            Text(summary.nextPayday.map { "until \(Self.weekday($0)) payday" } ?? "after upcoming bills")
                .font(WamuFont.mono(12))
                .foregroundStyle(Color.wamuDim)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .emberCard(padding: 16)
        .accessibilityElement(children: .combine)
    }

    private func billsCard(ids: Set<String>) -> some View {
        let subs = SubscriptionDetector().detect(in: txns.filter { ids.contains($0.accountId) }.map(\.snapshot))
        let now = Date.now
        let horizon = Calendar.current.date(byAdding: .day, value: 14, to: now) ?? now
        let due = subs.filter { $0.nextExpected >= Calendar.current.startOfDay(for: now) && $0.nextExpected <= horizon }
            .sorted { $0.nextExpected < $1.nextExpected }
        return Button { sheet = .bills } label: {
            VStack(alignment: .leading, spacing: 8) {
                Text("Bills due")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(Color.wamuMuted)
                Text(String(format: "%02d", due.count))
                    .font(.system(size: 28, weight: .medium).monospacedDigit())
                    .foregroundStyle(Color.wamuInk)
                if let next = due.first {
                    Text("next: \(next.merchant.lowercased()) \(Self.weekday(next.nextExpected).lowercased())")
                        .font(WamuFont.mono(12))
                        .foregroundStyle(EmberPalette.green)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                } else {
                    Text("none in 2 weeks")
                        .font(WamuFont.mono(12))
                        .foregroundStyle(EmberPalette.green)
                }
            }
            .emberCard(padding: 16)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }

    private func spentCard(ids: Set<String>) -> some View {
        let calendar = Calendar.current
        let now = Date.now
        let month = now.formatted(.dateTime.month(.wide))
        let spentNow = Self.spent(txns, ids: ids, in: now, throughDay: nil)
        let lastMonth = calendar.date(byAdding: .month, value: -1, to: now) ?? now
        let today = calendar.component(.day, from: now)
        let spentLast = Self.spent(txns, ids: ids, in: lastMonth, throughDay: today)
        let curves = SpendCurve.build(transactions: txns, accountIds: ids, now: now)
        let days = calendar.range(of: .day, in: .month, for: now)?.count ?? 30

        return Button { sheet = .insights } label: {
            VStack(alignment: .leading, spacing: 10) {
                Text("Spent in \(month)")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(Color.wamuMuted)
                HStack(alignment: .firstTextBaseline) {
                    Text(Money.format(spentNow))
                        .font(.system(size: 30, weight: .medium).monospacedDigit())
                        .foregroundStyle(Color.wamuInk)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                    Spacer()
                    if spentLast > 0 {
                        let change = (spentNow - spentLast) / spentLast * 100
                        let down = change <= 0
                        Text(String(format: "%.1f%% %@ vs %@", abs(change), down ? "↓" : "↑", lastMonth.formatted(.dateTime.month(.wide)).lowercased()))
                            .font(WamuFont.mono(12, weight: .medium))
                            .foregroundStyle(down ? EmberPalette.green : EmberPalette.red)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                }
                if curves.isEmpty {
                    Text("no spending yet this month")
                        .font(WamuFont.mono(12))
                        .foregroundStyle(Color.wamuDim)
                        .frame(maxWidth: .infinity, minHeight: 120)
                } else {
                    SpendCurvesChart(curves: curves, daysInMonth: days)
                        .frame(height: 150)
                    legend(curves)
                }
            }
            .emberCard(padding: 20)
        }
        .buttonStyle(.plain)
    }

    private func legend(_ curves: [SpendCurve]) -> some View {
        let columns = [GridItem(.flexible(), alignment: .leading), GridItem(.flexible(), alignment: .leading)]
        return LazyVGrid(columns: columns, alignment: .leading, spacing: 8) {
            ForEach(curves) { curve in
                HStack(spacing: 8) {
                    GlowDot(color: curve.color, size: 7)
                    Text(curve.category)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Color.wamuMuted)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    Text(Money.format(curve.total, showCents: false))
                        .font(WamuFont.mono(12))
                        .foregroundStyle(Color.wamuDim)
                }
            }
        }
    }

    private func forecastCard(_ line: PersonalSummary.ForecastLine) -> some View {
        HStack(alignment: .top, spacing: 12) {
            GlowDot(color: line.isWarning ? EmberPalette.red : EmberPalette.green, size: 8)
                .padding(.top, 5)
            Text(line.text)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(Color.wamuMuted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .emberCard(padding: 16)
    }

    private var shortcuts: some View {
        VStack(spacing: 0) {
            shortcutRow("Bills & subscriptions", symbol: "calendar") { sheet = .bills }
            Divider().overlay(Color.wamuLine)
            shortcutRow("Insights", symbol: "chart.pie") { sheet = .insights }
            if session.jointEnabled {
                Divider().overlay(Color.wamuLine)
                shortcutRow("Together", symbol: "person.2") { sheet = .together }
            }
        }
        .emberCard(padding: 4)
    }

    private func shortcutRow(_ title: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: symbol)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(Color.wamuMuted)
                    .frame(width: 32, height: 32)
                    .background(EmberPalette.selectedFill, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                Text(title)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(Color.wamuInk)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Color.wamuDim)
            }
            .padding(.horizontal, 12)
            .frame(minHeight: 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Helpers

    static func weekday(_ date: Date) -> String {
        date.formatted(.dateTime.weekday(.abbreviated))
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
