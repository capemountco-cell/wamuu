import SwiftData
import SwiftUI
import WamuCore

/// Accounts tab: your total, each bank account, and where this month's money went.
struct AccountsTab: View {
    @Environment(AppModel.self) private var model
    @Environment(Session.self) private var session
    @Query(sort: \BankAccount.name) private var accounts: [BankAccount]
    @Query(filter: #Predicate<Txn> { $0.isRemoved == false }, sort: \Txn.date, order: .reverse) private var txns: [Txn]

    var body: some View {
        let mine = accounts.filter { $0.ownership(myId: session.myId) == .mine }
        let shared = session.jointEnabled ? accounts.filter(\.isJoint) : []
        let total = mine.filter { $0.kind != .investment }.reduce(0) { $0 + $1.signedBalance }
        let ids = Set(mine.map(\.id))

        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        EmberScreenLabel(symbol: "building.columns", title: "Accounts")
                        Spacer()
                    }
                    .padding(.top, 8)

                    EmberHeading(primary: Money.format(total), secondary: "total", size: 38)
                        .padding(.top, 6)
                    Label("Only you can see these", systemImage: "lock.fill")
                        .font(WamuFont.mono(12))
                        .foregroundStyle(Color.wamuDim)

                    accountsCard(mine, showAdd: true)

                    if !shared.isEmpty {
                        Text("shared with \(session.partnerName ?? "partner")")
                            .emberMonoLabel()
                            .padding(.top, 6)
                        accountsCard(shared, showAdd: false)
                    }

                    whereItWent(ids: ids)
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
            .background(Color.wamuCream.ignoresSafeArea())
            .refreshable { await model.refresh(live: true) }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: String.self) { id in
                AccountDetailView(accountId: id)
            }
        }
    }

    private func accountsCard(_ list: [BankAccount], showAdd: Bool) -> some View {
        VStack(spacing: 0) {
            ForEach(Array(list.enumerated()), id: \.element.id) { index, account in
                if index > 0 { Divider().overlay(Color.wamuLine) }
                NavigationLink(value: account.id) {
                    AccountLine(account: account)
                }
                .buttonStyle(.plain)
            }
            if showAdd {
                if !list.isEmpty { Divider().overlay(Color.wamuLine) }
                Button {
                    Task { await model.linkBank() }
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "plus")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(Color.wamuMuted)
                            .frame(width: 40, height: 40)
                            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .stroke(Color.wamuLine, style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
                        Text("Add a bank with Plaid")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(Color.wamuMuted)
                        Spacer()
                        if model.isLinking { ProgressView().controlSize(.small) }
                    }
                    .padding(.horizontal, 14)
                    .frame(minHeight: 64)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(model.isLinking)
            }
        }
        .emberCard(padding: 4)
    }

    private func whereItWent(ids: Set<String>) -> some View {
        let calendar = Calendar.current
        let thisMonth = txns.filter { txn in
            ids.contains(txn.accountId) && txn.amount > 0 && calendar.isDate(txn.date, equalTo: .now, toGranularity: .month)
                && txn.category != "Transfer" && txn.category != "Loan Payments"
        }
        let totals = Dictionary(grouping: thisMonth, by: \.category)
            .map { (category: $0.key, total: $0.value.reduce(0) { $0 + $1.amount }) }
            .sorted { $0.total > $1.total }
        return VStack(alignment: .leading, spacing: 10) {
            Text("where it went · \(Date.now.formatted(.dateTime.month(.wide)))")
                .emberMonoLabel()
                .padding(.top, 8)
            VStack(spacing: 0) {
                if totals.isEmpty {
                    Text("no spending yet this month")
                        .font(WamuFont.mono(12))
                        .foregroundStyle(Color.wamuDim)
                        .frame(maxWidth: .infinity, minHeight: 56)
                }
                ForEach(Array(totals.enumerated()), id: \.element.category) { index, entry in
                    if index > 0 { Divider().overlay(Color.wamuLine) }
                    HStack(spacing: 12) {
                        GlowDot(color: EmberPalette.color(for: entry.category), size: 8)
                        Text(entry.category)
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(Color.wamuInk)
                        Spacer()
                        Text(Money.format(entry.total))
                            .font(WamuFont.mono(14))
                            .foregroundStyle(Color.wamuMuted)
                    }
                    .padding(.horizontal, 14)
                    .frame(minHeight: 52)
                }
            }
            .emberCard(padding: 4)
        }
    }
}

/// One bank account: institution initials, name and mask, balance and pending.
struct AccountLine: View {
    var account: BankAccount

    var body: some View {
        HStack(spacing: 12) {
            Text(InitialsTile.initials(account.institution ?? account.name))
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color.wamuInk)
                .frame(width: 40, height: 40)
                .background(EmberPalette.selectedFill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(EmberPalette.selectedLine, lineWidth: 1))
            VStack(alignment: .leading, spacing: 3) {
                Text(account.institution ?? account.name)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(Color.wamuInk)
                    .lineLimit(1)
                Text("\(account.kind.rawValue) \(account.mask.map { "•••• \($0)" } ?? "")")
                    .font(WamuFont.mono(12))
                    .foregroundStyle(Color.wamuDim)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 3) {
                Text(Money.format(account.signedBalance))
                    .font(.system(size: 16, weight: .medium).monospacedDigit())
                    .foregroundStyle(account.signedBalance < 0 ? EmberPalette.red : Color.wamuInk)
                if account.pendingAmount > 0.005 {
                    Text("\(Money.format(account.pendingAmount, showCents: false)) pending")
                        .font(WamuFont.mono(11, weight: .medium))
                        .foregroundStyle(EmberPalette.yellow)
                }
            }
        }
        .padding(.horizontal, 14)
        .frame(minHeight: 68)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}
