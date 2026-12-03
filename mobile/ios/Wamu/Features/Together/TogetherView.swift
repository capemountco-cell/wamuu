import SwiftData
import SwiftUI
import WamuCore

/// The couple's shared ledger: what each of you paid for shared things, colored by who paid,
/// with the commenters' photos on any transaction you have talked about.
struct TogetherView: View {
    @Environment(AppModel.self) private var model
    @Environment(Session.self) private var session
    @Query(sort: \BankAccount.name) private var accounts: [BankAccount]
    @Query(filter: #Predicate<Txn> { $0.isRemoved == false }, sort: \Txn.date, order: .reverse) private var txns: [Txn]
    @Query(sort: \ThreadMessage.createdAt) private var messages: [ThreadMessage]
    @Query private var people: [Person]
    @State private var filter: Filter = .all
    @State private var path = NavigationPath()
    @State private var confirmSettle = false

    enum Filter: Hashable {
        case all, mine, partner, comments
    }

    var body: some View {
        let household = Household(accounts: accounts, session: session)
        let ledger = model.ledger()
        let rows = ledgerRows(household: household)
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack {
                        Text("Together")
                            .font(WamuFont.display(28, weight: .heavy))
                            .foregroundStyle(Color.wamuInk)
                        Spacer()
                    }
                    .padding(.top, 4)
                    balanceCard(ledger: ledger, household: household)
                    chips(household: household)
                    list(rows: rows.filter(matches), household: household)
                }
                .padding(.horizontal, Metrics.pagePadding)
                .padding(.bottom, 24)
            }
            .background(Color.wamuCard.ignoresSafeArea())
            .safeAreaInset(edge: .bottom) { settleBar(ledger: ledger) }
            .refreshable { await model.refresh() }
            .navigationDestination(for: String.self) { id in ThreadView(transactionId: id) }
            .toolbar(.hidden, for: .navigationBar)
            .confirmationDialog(settleTitle(ledger.balance), isPresented: $confirmSettle, titleVisibility: .visible) {
                Button("Mark as settled") { Task { await model.settleUp() } }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Do this once the money has been sent. Every split so far is marked as paid back, for both of you.")
            }
        }
    }

    private var partnerFirst: String {
        session.partnerName?.split(separator: " ").first.map(String.init) ?? "Partner"
    }

    private func settleTitle(_ balance: Double) -> String {
        balance >= 0 ? "\(partnerFirst) pays you \(Money.format(balance))?" : "You pay \(partnerFirst) \(Money.format(-balance))?"
    }

    private func matches(_ row: LedgerRow) -> Bool {
        switch filter {
        case .all: return true
        case .mine: return row.payer == .mine
        case .partner: return row.payer == .partner
        case .comments: return !row.commenters.isEmpty
        }
    }

    // MARK: Rows

    struct LedgerRow: Identifiable {
        var id: String
        var title: String
        var date: Date
        var payer: Ownership
        var amount: Double
        var splitPercent: Int?
        var settled: Bool
        var commenters: [Person]
        var commentCount: Int
    }

    /// Split transactions and anything the two of you have commented on, newest first.
    private func ledgerRows(household: Household) -> [LedgerRow] {
        let cutoff = Calendar.current.date(byAdding: .day, value: -90, to: .now) ?? .distantPast
        var authors: [String: [String]] = [:]
        for message in messages where !(authors[message.transactionId]?.contains(message.authorId) ?? false) {
            authors[message.transactionId, default: []].append(message.authorId)
        }
        let byId = Dictionary(people.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return txns
            .filter { ($0.splitPercent != nil || $0.messageCount > 0) && $0.date >= cutoff }
            .map { txn in
                LedgerRow(id: txn.id, title: txn.merchant, date: txn.date, payer: household.ownership(txn), amount: txn.amount,
                          splitPercent: txn.splitPercent, settled: txn.settled,
                          commenters: (authors[txn.id] ?? []).compactMap { byId[$0] },
                          commentCount: txn.messageCount)
            }
    }

    // MARK: Sections

    private func balanceCard(ledger: SplitLedger, household: Household) -> some View {
        let paid = ledger.paidThisMonth()
        let share = ledger.myShareOfPaying()
        let me = people.first(where: \.isMe)
        let partner = people.first { !$0.isMe }
        let balance = ledger.balance
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .bottom) {
                HStack(spacing: 8) {
                    PersonAvatar(name: session.myName, photo: me?.avatarData, color: household.colors.mine, softColor: household.colors.mineSoft, size: 40)
                    VStack(alignment: .leading, spacing: 0) {
                        Text("You").font(.subheadline.weight(.bold))
                        Text("paid \(Money.format(paid.mine, showCents: false))").font(.caption).foregroundStyle(Color.wamuMuted)
                    }
                }
                Spacer()
                HStack(spacing: 8) {
                    VStack(alignment: .trailing, spacing: 0) {
                        Text(partnerFirst).font(.subheadline.weight(.bold))
                        Text("paid \(Money.format(paid.partner, showCents: false))").font(.caption).foregroundStyle(Color.wamuMuted)
                    }
                    PersonAvatar(name: session.partnerName ?? "Partner", photo: partner?.avatarData, color: household.colors.partner, softColor: household.colors.partnerSoft, size: 40)
                }
            }
            GeometryReader { proxy in
                HStack(spacing: 3) {
                    Capsule().fill(household.colors.mine).frame(width: max(6, (proxy.size.width - 3) * share))
                    Capsule().fill(household.colors.partner)
                }
            }
            .frame(height: 12)
            .accessibilityElement()
            .accessibilityLabel("This month you paid \(Int((share * 100).rounded())) percent of shared costs")
            HStack(alignment: .firstTextBaseline) {
                Text(abs(balance) < 0.005 ? "You're all square" : balance > 0 ? "\(partnerFirst) owes you" : "You owe \(partnerFirst)")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.wamuMuted)
                Spacer()
                Text(abs(balance) < 0.005 ? Money.format(0) : (balance > 0 ? "+" : "−") + Money.format(abs(balance)))
                    .font(.system(size: 34, weight: .heavy).monospacedDigit())
                    .foregroundStyle(abs(balance) < 0.005 ? Color.wamuInk : balance > 0 ? household.colors.mine : household.colors.partner)
                    .contentTransition(.numericText())
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
            }
        }
        .padding(16)
        .background(Color.wamuCream, in: RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous))
    }

    private func chips(household: Household) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                chip(.all, "All", dot: nil)
                chip(.mine, "You paid", dot: household.colors.mine)
                chip(.partner, "\(partnerFirst) paid", dot: household.colors.partner)
                chip(.comments, "Comments", dot: nil)
            }
        }
    }

    private func chip(_ value: Filter, _ title: String, dot: Color?) -> some View {
        let on = filter == value
        return Button {
            withAnimation(.snappy) { filter = value }
        } label: {
            HStack(spacing: 6) {
                if let dot { Circle().fill(dot).frame(width: 8, height: 8) }
                Text(title)
            }
            .font(.footnote.weight(.bold))
            .foregroundStyle(on ? Color.white : Color.wamuInk)
            .padding(.horizontal, 14)
            .frame(minHeight: Metrics.minTouch)
            .background(on ? Color.wamuNavy : Color.wamuCard, in: Capsule())
            .overlay(Capsule().stroke(on ? Color.clear : Color.wamuLine, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func list(rows: [LedgerRow], household: Household) -> some View {
        VStack(spacing: 0) {
            if rows.isEmpty {
                EmptyStateView(symbol: "person.2", title: "Nothing shared yet",
                               message: "Swipe left on a transaction in Activity and tap Split, or open it and choose Split. It shows up here in the color of whoever paid.")
                    .padding(.top, 24)
            }
            ForEach(rows) { row in
                NavigationLink(value: row.id) {
                    LedgerRowView(row: row, household: household, partnerFirst: partnerFirst)
                }
                .buttonStyle(.plain)
                .contextMenu { splitMenu(row: row) }
                Divider().overlay(Color.wamuLine)
            }
        }
    }

    @ViewBuilder
    private func splitMenu(row: LedgerRow) -> some View {
        if row.payer != .joint, let txn = txns.first(where: { $0.id == row.id }) {
            ForEach([50, 60, 40, 100], id: \.self) { percent in
                Button(SplitMenu.label(percent)) { Task { await model.setSplit(percent, txn: txn) } }
            }
            if row.splitPercent != nil {
                Button("Stop splitting", role: .destructive) { Task { await model.setSplit(nil, txn: txn) } }
            }
        }
    }

    private func settleBar(ledger: SplitLedger) -> some View {
        let balance = ledger.balance
        return VStack(spacing: 0) {
            Divider().overlay(Color.wamuLine)
            Button {
                confirmSettle = true
            } label: {
                Text(abs(balance) < 0.005 ? "All settled" : "Settle up \(Money.format(abs(balance)))")
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(abs(balance) < 0.005)
            .opacity(abs(balance) < 0.005 ? 0.5 : 1)
            .padding(.horizontal, Metrics.pagePadding)
            .padding(.vertical, 10)
        }
        .background(Color.wamuCard)
    }
}

/// One ledger line: the payer's color on the amount and dot, and the commenters' photos when there is a conversation.
private struct LedgerRowView: View {
    var row: TogetherView.LedgerRow
    var household: Household
    var partnerFirst: String

    var body: some View {
        let color = household.color(row.payer)
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(row.title)
                    .font(.body.weight(.bold))
                    .foregroundStyle(Color.wamuInk)
                    .lineLimit(1)
                HStack(spacing: 6) {
                    Circle().fill(color).frame(width: 8, height: 8)
                    Text("\(payerText) · \(DayFormat.short(row.date))")
                        .font(.footnote)
                        .foregroundStyle(Color.wamuMuted)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 4)
            if !row.commenters.isEmpty {
                HStack(spacing: 4) {
                    HStack(spacing: -8) {
                        ForEach(row.commenters.prefix(2)) { person in
                            let ownership: Ownership = person.isMe ? .mine : .partner
                            PersonAvatar(name: person.name, photo: person.avatarData, color: household.color(ownership),
                                         softColor: household.softColor(ownership), size: 28)
                                .background(Circle().fill(Color.wamuCard).padding(-2))
                        }
                    }
                    Label("\(row.commentCount)", systemImage: "bubble.left.fill")
                        .labelStyle(CompactLabelStyle())
                        .font(.caption.weight(.bold))
                        .foregroundStyle(Color.wamuMuted)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(row.commentCount) comments from \(row.commenters.map(\.name).joined(separator: " and "))")
            }
            VStack(alignment: .trailing, spacing: 3) {
                Text(amountText)
                    .font(.body.weight(.heavy).monospacedDigit())
                    .foregroundStyle(row.settled || row.splitPercent == nil ? Color.wamuInk : color)
                Text(detailText)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(Color.wamuMuted)
            }
            .frame(minWidth: 84, alignment: .trailing)
        }
        .padding(.vertical, 10)
        .frame(minHeight: 64)
        .contentShape(Rectangle())
        .opacity(row.settled ? 0.6 : 1)
    }

    private var payerText: String {
        switch row.payer {
        case .mine: return "You paid"
        case .partner: return "\(partnerFirst) paid"
        case .joint: return "From joint"
        }
    }

    /// What this moves between you: + when your partner owes you, − when you owe them.
    private var amountText: String {
        guard let percent = row.splitPercent, row.payer != .joint else { return Money.format(row.amount) }
        let share = row.amount * Double(percent) / 100
        return (row.payer == .mine ? "+" : "−") + Money.format(share)
    }

    private var detailText: String {
        if row.settled { return "Settled" }
        guard let percent = row.splitPercent, row.payer != .joint else { return row.payer == .joint ? "Joint" : "Not split" }
        return "\(percent)% of \(Money.format(row.amount))"
    }
}

private struct CompactLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 2) {
            configuration.icon
            configuration.title
        }
    }
}
