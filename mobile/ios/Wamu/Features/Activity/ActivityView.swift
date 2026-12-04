import SwiftData
import SwiftUI
import WamuCore

enum ActivityFilter: String, CaseIterable, Identifiable {
    case all = "All"
    case mine = "Mine"
    case partner = "Partner"
    case joint = "Joint"
    case toReview = "To review"
    case flagged = "Flagged"
    case threads = "Threads"

    var id: String { rawValue }
}

struct ActivityView: View {
    @Environment(AppModel.self) private var model
    @Environment(Session.self) private var session
    @Query(sort: \BankAccount.name) private var accounts: [BankAccount]
    @Query(filter: #Predicate<Txn> { $0.isRemoved == false }, sort: \Txn.date, order: .reverse) private var txns: [Txn]
    @Query(filter: #Predicate<StoredAlert> { $0.isDismissed == false }) private var alerts: [StoredAlert]
    @State private var filter: ActivityFilter = .all
    @State private var search = ""
    @State private var path = NavigationPath()

    var body: some View {
        let household = Household(accounts: accounts, session: session)
        let flagged = Set(alerts.compactMap(\.transactionId))
        let visible = filtered(household: household, flagged: flagged)
        let groups = Dictionary(grouping: visible) { Calendar.current.startOfDay(for: $0.date) }
        let days = groups.keys.sorted(by: >)

        NavigationStack(path: $path) {
            List {
                Section {
                    hero(household: household, flagged: flagged)
                        .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 8, trailing: 16))
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                }

                Section {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(ActivityFilter.allCases) { option in
                                FilterChip(title: title(for: option, household: household), isSelected: filter == option) {
                                    filter = option
                                }
                            }
                        }
                        .padding(.horizontal, 2)
                    }
                    .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                }

                if visible.isEmpty {
                    EmptyStateView(symbol: "line.3.horizontal.decrease.circle", title: "Nothing here", message: emptyMessage)
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                }

                ForEach(days, id: \.self) { day in
                    let items = groups[day] ?? []
                    Section {
                        ForEach(items) { txn in
                            NavigationLink(value: txn.id) {
                                TransactionRow(txn: txn, household: household, isFlagged: flagged.contains(txn.id))
                            }
                            .swipeActions(edge: .leading, allowsFullSwipe: true) {
                                Button {
                                    path.append(txn.id)
                                } label: {
                                    Label("Discuss", systemImage: "bubble.left.and.bubble.right.fill")
                                }
                                .tint(.wamuNavy)
                            }
                            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                Button {
                                    Task { await model.setReviewed(!txn.reviewed, txn: txn) }
                                } label: {
                                    Label(txn.reviewed ? "Unreview" : "Reviewed", systemImage: txn.reviewed ? "arrow.uturn.backward.circle" : "checkmark.circle.fill")
                                }
                                .tint(txn.reviewed ? .wamuMuted : .wamuGreen)
                                if household.ownership(txn) != .joint {
                                    Button {
                                        Task { await model.setSplit(txn.splitPercent == nil ? 50 : nil, txn: txn) }
                                    } label: {
                                        Label(txn.splitPercent == nil ? "Split" : "Unsplit", systemImage: "person.2.fill")
                                    }
                                    .tint(household.color(household.ownership(txn)))
                                }
                            }
                        }
                    } header: {
                        HStack {
                            Text(DayFormat.header(day))
                            Spacer()
                            let spent = items.filter { $0.amount > 0 && $0.category != "Transfer" }.reduce(0) { $0 + $1.amount }
                            if spent > 0 {
                                Text(Money.format(spent))
                            }
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.wamuMuted)
                    }
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(Color.wamuCream.ignoresSafeArea())
            .searchable(text: $search, prompt: "Search merchants or categories")
            .refreshable { await model.refresh(live: true) }
            .navigationTitle("Activity")
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: String.self) { id in
                ThreadView(transactionId: id)
            }
            .safeAreaInset(edge: .bottom) {
                if txns.contains(where: { !$0.reviewed }) && filter == .all {
                    Text("Swipe right to discuss · swipe left to mark reviewed")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(Color.wamuMuted)
                        .padding(.vertical, 6)
                        .frame(maxWidth: .infinity)
                        .background(.ultraThinMaterial)
                }
            }
        }
    }

    private var emptyMessage: String {
        switch filter {
        case .toReview: return "You're all caught up. Every transaction has been reviewed."
        case .flagged: return "No strange charges right now."
        case .threads: return "Swipe right on any transaction to start a conversation about it."
        default: return search.isEmpty ? "Transactions from both of you will appear here." : "No transactions match \"\(search)\"."
        }
    }

    private func title(for option: ActivityFilter, household: Household) -> String {
        switch option {
        case .partner: return household.partnerName
        case .toReview:
            let count = txns.filter { !$0.reviewed }.count
            return count > 0 ? "To review · \(count)" : "To review"
        default: return option.rawValue
        }
    }

    private func filtered(household: Household, flagged: Set<String>) -> [Txn] {
        let query = search.trimmingCharacters(in: .whitespaces).lowercased()
        return txns.filter { txn in
            let matchesFilter: Bool
            switch filter {
            case .all: matchesFilter = true
            case .mine: matchesFilter = household.ownership(txn) == .mine
            case .partner: matchesFilter = household.ownership(txn) == .partner
            case .joint: matchesFilter = household.ownership(txn) == .joint
            case .toReview: matchesFilter = !txn.reviewed
            case .flagged: matchesFilter = flagged.contains(txn.id)
            case .threads: matchesFilter = txn.messageCount > 0
            }
            guard matchesFilter else { return false }
            guard !query.isEmpty else { return true }
            return txn.merchant.lowercased().contains(query) || txn.category.lowercased().contains(query) || txn.rawName.lowercased().contains(query)
        }
    }

    /// Silver top section: this month's spending and what still needs a look.
    private func hero(household: Household, flagged: Set<String>) -> some View {
        let calendar = Calendar.current
        let thisMonth = txns.filter { calendar.isDate($0.date, equalTo: .now, toGranularity: .month) }
        let spent = thisMonth.filter { $0.amount > 0 && $0.category != "Transfer" && $0.category != "Loan Payments" }.reduce(0) { $0 + $1.amount }
        let toReview = txns.filter { !$0.reviewed }.count
        return SilverCard {
            HStack {
                Text("Spent in \(Date.now.formatted(.dateTime.month(.wide)))")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(Color.wamuSilverText)
                Spacer()
                DarkChip(text: session.jointEnabled ? "JOINT VIEW" : "PRIVATE", symbol: session.jointEnabled ? "person.2.fill" : "lock.fill")
            }
            Text(Money.format(spent))
                .font(.system(size: 46, weight: .semibold).monospacedDigit())
                .gradientText()
                .tracking(-1)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            HStack(spacing: 10) {
                Button { filter = .toReview } label: {
                    Label("\(toReview) to review", systemImage: "checkmark.circle")
                }
                .buttonStyle(PrimaryButtonStyle())
                Button { filter = .flagged } label: {
                    Label("\(flagged.count) flagged", systemImage: "flag")
                }
                .buttonStyle(SecondaryButtonStyle())
            }
            .padding(.top, 6)
        }
    }
}
