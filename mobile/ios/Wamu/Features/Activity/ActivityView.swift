import SwiftData
import SwiftUI
import WamuCore

/// Whose transactions to show.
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

struct ActivityView: View {
    @Environment(AppModel.self) private var model
    @Environment(Session.self) private var session
    @Query(sort: \BankAccount.name) private var accounts: [BankAccount]
    @Query(filter: #Predicate<Txn> { $0.isRemoved == false }, sort: \Txn.date, order: .reverse) private var txns: [Txn]
    @Query(filter: #Predicate<StoredAlert> { $0.isDismissed == false }) private var alerts: [StoredAlert]
    @State private var owner: ActivityOwner = .everyone
    @State private var filter: ActivityFilter = .all
    @State private var search = ""
    @State private var isSearching = false
    @State private var path = NavigationPath()

    var body: some View {
        let household = Household(accounts: accounts, session: session)
        let flags = TransactionFlag.index(alerts)
        let visible = filtered(household: household, flagged: Set(flags.keys))
        let groups = Dictionary(grouping: visible) { Calendar.current.startOfDay(for: $0.date) }
        let days = groups.keys.sorted(by: >)

        NavigationStack(path: $path) {
            List {
                Section {
                    header(household: household, flagged: flags.count)
                        .listRowInsets(EdgeInsets(top: 4, leading: 20, bottom: 4, trailing: 20))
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
                                TransactionRow(txn: txn, household: household, flag: flags[txn.id], showOwner: session.jointEnabled)
                            }
                            .listRowBackground(Color.white.opacity(0.8))
                            .listRowSeparatorTint(Color.wamuLine)
                            .swipeActions(edge: .leading, allowsFullSwipe: true) {
                                Button {
                                    path.append(txn.id)
                                } label: {
                                    Label("Note", systemImage: "text.bubble")
                                }
                                .tint(.wamuNavy)
                            }
                            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                Button {
                                    Task { await model.setReviewed(!txn.reviewed, txn: txn) }
                                } label: {
                                    Label(txn.reviewed ? "Unreview" : "Reviewed", systemImage: txn.reviewed ? "arrow.uturn.backward.circle" : "checkmark.circle")
                                }
                                .tint(Color(hex: 0x5A5B62))
                                if session.splittingEnabled, session.jointEnabled, household.ownership(txn) != .joint {
                                    Button {
                                        Task { await model.setSplit(txn.splitPercent == nil ? 50 : nil, txn: txn) }
                                    } label: {
                                        Label(txn.splitPercent == nil ? "Split" : "Unsplit", systemImage: "person.2")
                                    }
                                    .tint(Color(hex: 0x3A3B40))
                                }
                            }
                        }
                    } header: {
                        HStack {
                            Text(day > Date.now ? "Upcoming" : (items.allSatisfy(\.pending) ? "Pending" : DayFormat.header(day)))
                            Spacer()
                            let spent = items.filter { $0.amount > 0 && $0.category != "Transfer" }.reduce(0) { $0 + $1.amount }
                            if spent > 0 {
                                Text(Money.format(spent))
                            }
                        }
                        .emberMonoLabel()
                    }
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(SilverPage())
            .refreshable { await model.refresh(live: true) }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: String.self) { id in
                ThreadView(transactionId: id)
            }
            .reportsNavigationDepth(path.count)
            .safeAreaInset(edge: .bottom) { Color.clear.frame(height: FloatingTabBar.reservedHeight) }
        }
    }

    private func header(household: Household, flagged: Int) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .center) {
                Text("Activity")
                    .font(WamuFont.serif(40))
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
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(Color(hex: 0x3A3B40))
                        .frame(width: Metrics.minTouch, height: Metrics.minTouch)
                        .background(LinearGradient(colors: [.white, Color(hex: 0xECECEE)], startPoint: .top, endPoint: .bottom), in: Circle())
                        .overlay(Circle().stroke(Color.black.opacity(0.08), lineWidth: 1))
                }
                .accessibilityLabel("Filter")
                SilverIconButton(symbol: "magnifyingglass", label: "Search") {
                    withAnimation(.snappy) { isSearching.toggle() }
                    if !isSearching { search = "" }
                }
            }
            .padding(.top, 8)

            if isSearching {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(Color.wamuDim)
                    TextField("", text: $search, prompt: Text("Search merchants or categories").foregroundStyle(Color.wamuDim))
                        .font(.system(size: 15))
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
                .padding(.horizontal, 14)
                .frame(height: 44)
                .background(Color.white, in: Capsule())
                .overlay(Capsule().stroke(Color.wamuLine, lineWidth: 1))
            }

            if session.jointEnabled {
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
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Color.wamuInk)
                    .padding(.horizontal, 12)
                    .frame(height: 32)
                    .background(Color.white, in: Capsule())
                    .overlay(Capsule().stroke(Color.wamuLine, lineWidth: 1))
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

    private func filtered(household: Household, flagged: Set<String>) -> [Txn] {
        let query = search.trimmingCharacters(in: .whitespaces).lowercased()
        return txns.filter { txn -> Bool in
            if session.jointEnabled {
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
