import SwiftData
import SwiftUI
import WamuCore

struct HomeView: View {
    var selectTab: (AppTab) -> Void

    @Environment(AppModel.self) private var model
    @Environment(Session.self) private var session
    @Query(sort: \BankAccount.name) private var accounts: [BankAccount]
    @Query(filter: #Predicate<Txn> { $0.isRemoved == false }, sort: \Txn.date, order: .reverse) private var txns: [Txn]
    @Query(filter: #Predicate<StoredAlert> { $0.isDismissed == false }, sort: \StoredAlert.createdAt, order: .reverse) private var alerts: [StoredAlert]
    @State private var path = NavigationPath()
    @State private var showSettings = false
    @State private var showAlerts = false

    var body: some View {
        let household = Household(accounts: accounts, session: session)
        let flagged = Set(alerts.compactMap(\.transactionId))
        NavigationStack(path: $path) {
            ScrollView {
                VStack(spacing: 22) {
                    header(household: household)
                    if session.mode == .live && accounts.isEmpty {
                        ConnectBankCard()
                            .padding(.horizontal, Metrics.pagePadding)
                    }
                    if session.mode == .live, session.partnerName == nil, let code = session.inviteCode {
                        InvitePartnerCard(code: code)
                            .padding(.horizontal, Metrics.pagePadding)
                    }
                    if !sortedAlerts.isEmpty {
                        alertsSection
                    }
                    upcomingSection
                    activitySection(household: household, flagged: flagged)
                }
                .padding(.bottom, 32)
            }
            .background(Color.wamuCream.ignoresSafeArea())
            .refreshable { await model.refresh() }
            .navigationDestination(for: String.self) { id in
                ThreadView(transactionId: id)
            }
            .toolbar(.hidden, for: .navigationBar)
            .sheet(isPresented: $showSettings) { SettingsView() }
            .sheet(isPresented: $showAlerts) {
                AlertsSheet(onOpen: { id in
                    showAlerts = false
                    path.append(id)
                })
            }
        }
    }

    private var sortedAlerts: [StoredAlert] {
        alerts.sorted { lhs, rhs in
            if lhs.urgent != rhs.urgent { return lhs.urgent }
            if lhs.kind.priority != rhs.kind.priority { return lhs.kind.priority < rhs.kind.priority }
            return lhs.createdAt > rhs.createdAt
        }
    }

    private var greeting: String {
        let hour = Calendar.current.component(.hour, from: .now)
        switch hour {
        case 5..<12: return "Good morning"
        case 12..<17: return "Good afternoon"
        default: return "Good evening"
        }
    }

    private func cash(for ownership: Ownership?) -> Double {
        accounts
            .filter { $0.kind == .checking || $0.kind == .savings }
            .filter { ownership == nil || $0.ownership(myId: session.myId) == ownership }
            .reduce(0) { $0 + $1.currentBalance }
    }

    private func header(household: Household) -> some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("WAMU")
                        .font(.system(size: 15, weight: .heavy, design: .rounded))
                        .tracking(3)
                        .foregroundStyle(.white.opacity(0.9))
                    Spacer()
                    Button { showAlerts = true } label: {
                        Image(systemName: "bell.fill")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: Metrics.minTouch, height: Metrics.minTouch)
                            .overlay(alignment: .topTrailing) {
                                if !alerts.isEmpty {
                                    Text("\(alerts.count)")
                                        .font(.caption2.weight(.bold))
                                        .foregroundStyle(Color.wamuRed)
                                        .padding(.horizontal, 5)
                                        .frame(minWidth: 18, minHeight: 18)
                                        .background(.white, in: Capsule())
                                        .offset(x: -2, y: 4)
                                }
                            }
                    }
                    .accessibilityLabel("Alerts, \(alerts.count)")
                    Button { showSettings = true } label: {
                        AvatarView(name: session.myName, color: .wamuRedDeep, size: 36)
                            .frame(width: Metrics.minTouch, height: Metrics.minTouch)
                    }
                    .accessibilityLabel("Settings")
                }
                Text("\(greeting), \(session.greetingName)")
                    .font(WamuFont.display(30, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.top, 8)
                Text("Here's a glance at your money together")
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.85))
            }
            .padding(.horizontal, Metrics.pagePadding)
            .padding(.top, 8)
            .padding(.bottom, 70)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                LinearGradient(colors: [Color.wamuRed, Color.wamuRedDeep], startPoint: .topLeading, endPoint: .bottomTrailing)
                    .clipShape(UnevenRoundedRectangle(bottomLeadingRadius: 32, bottomTrailingRadius: 32, style: .continuous))
                    .ignoresSafeArea(edges: .top)
            )

            cashCard(household: household)
                .padding(.horizontal, Metrics.pagePadding)
                .padding(.top, -54)
        }
    }

    private func cashCard(household: Household) -> some View {
        let forecasts = OverdraftForecaster(warningThreshold: session.lowBalanceThreshold)
            .forecast(accounts: accounts.map(\.snapshot), transactions: txns.map(\.snapshot))
        let worst = forecasts.min { $0.lowestBalance < $1.lowestBalance }
        return VStack(alignment: .leading, spacing: 14) {
            Text("Cash on hand")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color.wamuMuted)
            Text(Money.format(cash(for: nil)))
                .font(WamuFont.display(38, weight: .bold))
                .foregroundStyle(Color.wamuInk)
                .minimumScaleFactor(0.6)
                .lineLimit(1)
            HStack(spacing: 0) {
                ForEach([Ownership.mine, .partner, .joint], id: \.self) { owner in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Circle().fill(household.color(owner)).frame(width: 8, height: 8)
                            Text(household.label(owner))
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(Color.wamuMuted)
                                .lineLimit(1)
                        }
                        Text(Money.format(cash(for: owner), showCents: false))
                            .font(WamuFont.number(16))
                            .foregroundStyle(Color.wamuInk)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            if let worst, worst.risk != .none {
                Divider()
                HStack(spacing: 10) {
                    Image(systemName: worst.risk >= .high ? "exclamationmark.triangle.fill" : "gauge.with.dots.needle.33percent")
                        .foregroundStyle(worst.risk >= .high ? Color.wamuRed : Color.wamuGold)
                    Text("\(worst.accountName) could dip to \(Money.format(worst.lowestBalance)) by \(DayFormat.short(worst.lowestDate))")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Color.wamuInk)
                }
            } else if !accounts.isEmpty {
                Divider()
                HStack(spacing: 10) {
                    Image(systemName: "checkmark.shield.fill").foregroundStyle(Color.wamuGreen)
                    Text("No overdraft risk in the next 14 days")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Color.wamuInk)
                }
            }
        }
        .wamuCard(padding: 20)
    }

    private var alertsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Smart alerts").font(WamuFont.display(22)).foregroundStyle(Color.wamuInk)
                Spacer()
                Button("See all") { showAlerts = true }
                    .font(.subheadline.weight(.semibold))
                    .frame(minHeight: Metrics.minTouch)
            }
            .padding(.horizontal, Metrics.pagePadding)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(sortedAlerts.prefix(6)) { alert in
                        AlertCard(alert: alert, onOpen: {
                            if let id = alert.transactionId {
                                path.append(id)
                            } else if alert.kind == .upcomingBill || alert.kind == .priceIncrease || alert.kind == .newSubscription {
                                selectTab(.bills)
                            } else {
                                selectTab(.accounts)
                            }
                        }, onDismiss: { model.dismiss(alert) })
                        .frame(width: 280)
                    }
                }
                .padding(.horizontal, Metrics.pagePadding)
                .padding(.vertical, 4)
            }
        }
    }

    private var upcomingSection: some View {
        let subs = SubscriptionDetector().detect(in: txns.map(\.snapshot)).prefix(3)
        return Group {
            if !subs.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("Coming up").font(WamuFont.display(22)).foregroundStyle(Color.wamuInk)
                        Spacer()
                        Button("Bills") { selectTab(.bills) }
                            .font(.subheadline.weight(.semibold))
                            .frame(minHeight: Metrics.minTouch)
                    }
                    VStack(spacing: 0) {
                        ForEach(Array(subs.enumerated()), id: \.element.id) { index, sub in
                            if index > 0 { Divider().padding(.leading, 56) }
                            BillRow(subscription: sub)
                        }
                    }
                    .wamuCard(padding: 12)
                }
                .padding(.horizontal, Metrics.pagePadding)
            }
        }
    }

    private func activitySection(household: Household, flagged: Set<String>) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Recent activity").font(WamuFont.display(22)).foregroundStyle(Color.wamuInk)
                Spacer()
                Button("See all") { selectTab(.activity) }
                    .font(.subheadline.weight(.semibold))
                    .frame(minHeight: Metrics.minTouch)
            }
            if txns.isEmpty {
                EmptyStateView(symbol: "tray", title: "No activity yet", message: "Once a bank is connected, every transaction from both of you shows up here.")
                    .wamuCard()
            } else {
                VStack(spacing: 12) {
                    ForEach(txns.prefix(8)) { txn in
                        FeedCard(txn: txn, household: household, isFlagged: flagged.contains(txn.id),
                                 onOpen: { path.append(txn.id) },
                                 onToggleReviewed: { Task { await model.setReviewed(!txn.reviewed, txn: txn) } })
                    }
                }
            }
        }
        .padding(.horizontal, Metrics.pagePadding)
    }
}

/// A transaction card in the shared feed, with discuss and review actions.
struct FeedCard: View {
    var txn: Txn
    var household: Household
    var isFlagged: Bool
    var onOpen: () -> Void
    var onToggleReviewed: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            Button(action: onOpen) {
                TransactionRow(txn: txn, household: household, isFlagged: isFlagged)
                    .padding(.horizontal, 14)
                    .padding(.top, 8)
            }
            .buttonStyle(.plain)
            Divider().padding(.horizontal, 14)
            HStack(spacing: 0) {
                Button(action: onOpen) {
                    Label(txn.messageCount > 0 ? "\(txn.messageCount) in thread" : "Discuss", systemImage: "bubble.left.and.bubble.right")
                        .frame(maxWidth: .infinity, minHeight: Metrics.minTouch)
                }
                Divider().frame(height: 20)
                Button(action: onToggleReviewed) {
                    Label(txn.reviewed ? "Reviewed" : "Mark reviewed", systemImage: txn.reviewed ? "checkmark.circle.fill" : "checkmark.circle")
                        .frame(maxWidth: .infinity, minHeight: Metrics.minTouch)
                }
                .foregroundStyle(txn.reviewed ? Color.wamuGreen : Color.wamuMuted)
            }
            .font(.footnote.weight(.semibold))
            .foregroundStyle(Color.wamuMuted)
            .buttonStyle(.plain)
        }
        .background(Color.wamuCard, in: RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous))
        .shadow(color: Color.wamuInk.opacity(0.05), radius: 10, x: 0, y: 3)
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
