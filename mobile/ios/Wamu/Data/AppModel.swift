import BackgroundTasks
import Foundation
import SwiftData
import SwiftUI
import WamuCore

/// The app's single source of truth: owns persistence, talks to the server and runs the alert engine.
@MainActor
@Observable
final class AppModel {
    static let refreshTaskId = "com.wamu.app.refresh"
    /// A longer background sync iOS runs when the phone is idle (often overnight or on the charger).
    static let syncTaskId = "com.wamu.app.sync"
    private static let renamedCashAppKey = "wamu.renamedCashApp"

    let session: Session
    let container: ModelContainer
    var context: ModelContext { container.mainContext }

    var isSyncing = false
    var isLinking = false
    var errorMessage: String?
    /// Transaction whose thread is on screen, so its messages are not counted as unread.
    var openThreadId: String?
    /// Transaction to open from a notification tap.
    var pendingDeepLink: String?
    /// Bumped after every merge so views that compute derived data refresh.
    var revision = 0

    private let plaid = PlaidLinkPresenter()

    init(session: Session, inMemory: Bool = false) {
        self.session = session
        let configuration = ModelConfiguration(isStoredInMemoryOnly: inMemory)
        do {
            container = try ModelContainer(for: Person.self, BankAccount.self, Txn.self, ThreadMessage.self, StoredAlert.self, configurations: configuration)
        } catch {
            // A broken store should never brick the app: start from an empty in-memory store.
            container = try! ModelContainer(for: Person.self, BankAccount.self, Txn.self, ThreadMessage.self, StoredAlert.self,
                                            configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        }
    }

    var api: APIClient { APIClient(baseURL: session.serverURL, token: session.token) }

    // MARK: - Queries

    func people() -> [Person] { (try? context.fetch(FetchDescriptor<Person>())) ?? [] }
    func accounts() -> [BankAccount] { (try? context.fetch(FetchDescriptor<BankAccount>(sortBy: [SortDescriptor(\.name)]))) ?? [] }
    func transactions() -> [Txn] {
        let descriptor = FetchDescriptor<Txn>(predicate: #Predicate { $0.isRemoved == false }, sortBy: [SortDescriptor(\.date, order: .reverse)])
        return (try? context.fetch(descriptor)) ?? []
    }
    func messages(for transactionId: String) -> [ThreadMessage] {
        let descriptor = FetchDescriptor<ThreadMessage>(predicate: #Predicate { $0.transactionId == transactionId }, sortBy: [SortDescriptor(\.createdAt)])
        return (try? context.fetch(descriptor)) ?? []
    }
    func transaction(id: String) -> Txn? {
        var descriptor = FetchDescriptor<Txn>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return try? context.fetch(descriptor).first
    }
    func account(id: String) -> BankAccount? {
        var descriptor = FetchDescriptor<BankAccount>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return try? context.fetch(descriptor).first
    }

    func accountSnapshots() -> [AccountSnapshot] { accounts().map { $0.snapshot(myId: session.myId) } }

    var me: Person? { people().first(where: \.isMe) }
    var partner: Person? { people().first { !$0.isMe } }

    func ownership(of account: BankAccount) -> Ownership { account.ownership(myId: session.myId) }

    func ownership(ofTransaction txn: Txn) -> Ownership {
        guard let account = account(id: txn.accountId) else { return .joint }
        return ownership(of: account)
    }

    func color(for ownership: Ownership) -> Color {
        Household.palette(session: session).color(ownership)
    }

    func label(for ownership: Ownership) -> String {
        switch ownership {
        case .mine: return session.greetingName.isEmpty ? "You" : session.greetingName
        case .partner: return session.partnerName ?? "Partner"
        case .joint: return "Joint"
        }
    }

    func name(forPerson id: String) -> String {
        people().first { $0.id == id }?.name ?? (id == session.myId ? session.myName : (session.partnerName ?? "Partner"))
    }

    func ownershipMap() -> [String: Ownership] {
        Dictionary(uniqueKeysWithValues: accounts().map { ($0.id, ownership(of: $0)) })
    }

    // MARK: - Onboarding

    func startLive(name: String, inviteCode: String?) async throws {
        var client = APIClient(baseURL: session.serverURL, token: nil)
        let registration = try await client.register(name: name)
        session.token = registration.token
        session.myId = registration.memberId
        session.myName = name
        client.token = registration.token
        let household: HouseholdDTO
        if let inviteCode, !inviteCode.isEmpty {
            household = try await client.joinHousehold(code: inviteCode)
        } else {
            household = try await client.createHousehold()
        }
        clearLocalData()
        apply(household: household)
        session.hasHousehold = true
        session.syncCursor = nil
        session.mode = .live
        await refresh()
    }

    func startDemo(name: String, partnerName: String) {
        clearLocalData()
        session.token = nil
        session.myId = SampleData.myId
        session.myName = name
        session.partnerName = partnerName
        session.myColorHex = nil
        session.partnerColorHex = nil
        session.inviteCode = nil
        session.hasHousehold = true
        session.mode = .demo
        reseedDemo()
    }

    func signOut() async {
        if session.mode == .live {
            try? await api.leave()
        }
        clearLocalData()
        session.reset()
    }

    func clearLocalData() {
        try? context.delete(model: ThreadMessage.self)
        try? context.delete(model: Txn.self)
        try? context.delete(model: BankAccount.self)
        try? context.delete(model: StoredAlert.self)
        try? context.delete(model: Person.self)
        try? context.save()
        revision += 1
    }

    private func apply(household: HouseholdDTO) {
        session.inviteCode = household.inviteCode
        let existing = Dictionary(uniqueKeysWithValues: people().map { ($0.id, $0) })
        for member in household.members {
            let photo = member.avatar.flatMap { Data(base64Encoded: $0) }
            if let person = existing[member.id] {
                person.name = member.name
                person.isMe = member.id == session.myId
                person.colorHex = member.color
                person.avatarData = photo
            } else {
                context.insert(Person(id: member.id, name: member.name, isMe: member.id == session.myId, colorHex: member.color, avatarData: photo))
            }
        }
        session.myColorHex = household.members.first { $0.id == session.myId }?.color
        if let mine = household.members.first(where: { $0.id == session.myId }) {
            session.jointEnabled = mine.sharingEnabled ?? false
        }
        if let partner = household.members.first(where: { $0.id != session.myId }) {
            session.partnerName = partner.name
            session.partnerColorHex = partner.color
        }
    }

    // MARK: - Bank linking

    func linkBank() async {
        guard session.mode == .live else {
            errorMessage = "Bank linking needs a WAMU account. Sign out of the sample household and start a real one."
            return
        }
        isLinking = true
        defer { isLinking = false }
        do {
            let token = try await api.linkToken()
            guard let publicToken = try await plaid.open(linkToken: token) else { return }
            let feed = try await api.exchange(publicToken: publicToken)
            merge(feed: feed, notify: false)
            evaluateAlerts(notify: false)
            await writeForecastAlerts(notifying: [])
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: - Sync

    /// live: ask the banks for up-to-the-minute balances (pull to refresh, and opening the app when
    /// the last live check is more than a few minutes old).
    /// When the banks were last asked for live balances (kept in memory; each live check costs a Plaid call).
    @ObservationIgnored private var lastLiveSync: Date?

    func refresh(live: Bool = false) async {
        switch session.mode {
        case .live:
            guard !isSyncing else { return }
            isSyncing = true
            defer { isSyncing = false }
            do {
                await flushPendingMessages()
                let wantLive = live || (lastLiveSync.map { Date.now.timeIntervalSince($0) > 5 * 60 } ?? true)
                let feed = try await api.sync(since: session.syncCursor, live: wantLive)
                if wantLive { lastLiveSync = .now }
                if let problem = feed.errors?.first {
                    errorMessage = problem.localizedCaseInsensitiveContains("login")
                        ? "\(problem)\n\nOpen Settings and reconnect this bank to keep it up to date."
                        : problem
                }
                if merge(feed: feed, notify: true) {
                    merge(feed: try await api.feed(since: nil), notify: false)
                }
                if !UserDefaults.standard.bool(forKey: Self.renamedCashAppKey) {
                    // Once: fetch everything again so older Cash App payments get their clearer names.
                    merge(feed: try await api.feed(since: nil), notify: false)
                    UserDefaults.standard.set(true, forKey: Self.renamedCashAppKey)
                }
                let waiting = evaluateAlerts(notify: true)
                session.lastSyncAt = .now
                await writeForecastAlerts(notifying: waiting)
            } catch {
                errorMessage = error.localizedDescription
            }
            await registerPushIfNeeded()
        case .demo:
            evaluateAlerts(notify: false)
            session.lastSyncAt = .now
        case .onboarding:
            break
        }
        scheduleBackgroundRefresh()
    }

    /// Lightweight poll used while a thread is open so the conversation feels live.
    func pollMessages() async {
        guard session.mode == .live else { return }
        do {
            let feed = try await api.feed(since: session.syncCursor)
            if merge(feed: feed, notify: true) {
                merge(feed: try await api.feed(since: nil), notify: false)
            }
        } catch {
            // Polling is best-effort; the next pull-to-refresh will surface errors.
        }
    }

    /// Quick check while the app is open: reads what the server already has (Plaid tells the
    /// server the moment something changes at the bank), with no extra calls to the bank.
    func checkForUpdates() async {
        guard session.mode == .live, !isSyncing else { return }
        do {
            let feed = try await api.feed(since: session.syncCursor)
            if merge(feed: feed, notify: true) {
                merge(feed: try await api.feed(since: nil), notify: false)
            }
            _ = evaluateAlerts(notify: true)
            session.lastSyncAt = .now
        } catch {
            // Best effort; the next check or pull to refresh tries again.
        }
    }

    /// A background turn: from iOS's own schedule, or woken by a push from the server.
    /// Plaid tells the server the moment a bank has news, so the server is already up to date:
    /// a push only reads what it has, and a scheduled turn asks Plaid without waiting on the bank.
    /// Both stay well inside the ~30 seconds iOS allows, so iOS keeps granting turns.
    func backgroundRefresh(fromPush: Bool = false) async {
        guard session.mode == .live else { return }
        do {
            let feed = fromPush ? try await api.feed(since: session.syncCursor) : try await api.sync(since: session.syncCursor, live: false)
            if merge(feed: feed, notify: true) {
                merge(feed: try await api.feed(since: nil), notify: false)
            }
            let waiting = evaluateAlerts(notify: true)
            session.lastSyncAt = .now
            await writeForecastAlerts(notifying: waiting)
        } catch {
            // Try again at the next scheduled refresh.
        }
        scheduleBackgroundRefresh()
    }

    // MARK: - Keep awake

    @ObservationIgnored private var awakeLoop: Task<Void, Never>?

    /// Starts or stops the silent audio that keeps WAMU running (Settings, Background), and while
    /// the app is in the background, checks for news every minute. In the foreground the screen's
    /// own 30-second check runs instead.
    func updateKeepAwake(appActive: Bool) {
        let on = session.mode == .live && session.keepAwake
        if on {
            KeepAwake.shared.start()
        } else {
            KeepAwake.shared.stop()
        }
        awakeLoop?.cancel()
        awakeLoop = nil
        guard on, !appActive else { return }
        awakeLoop = Task { [weak self] in
            var tick = 0
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(60))
                guard let self, !Task.isCancelled else { return }
                tick += 1
                // The server hears from Plaid as soon as a bank has news, so reading it is enough;
                // every half hour also ask Plaid directly, in case a webhook went missing.
                if tick % 30 == 0 {
                    await self.backgroundRefresh()
                } else {
                    await self.checkForUpdates()
                }
            }
        }
    }

    // MARK: - Push

    /// iOS handed over this phone's push token (signed builds only).
    func didReceivePushToken(_ token: String) async {
        session.pushToken = token
        await registerPushIfNeeded()
    }

    /// Tells the server this phone's push token and settings when either changed. Until the
    /// server confirms it sends pushes, the phone keeps posting its own notifications.
    func registerPushIfNeeded() async {
        guard session.mode == .live, let token = session.pushToken else { return }
        let prefs = PushPrefsDTO(myActivity: session.notifyMyActivity,
                                 partnerActivity: session.jointEnabled && session.notifyPartnerActivity,
                                 messages: session.notifyMessages,
                                 transfers: session.notifyTransfers)
        let signature = "\(session.myId)|\(token)|\(prefs.myActivity)|\(prefs.partnerActivity)|\(prefs.messages)|\(prefs.transfers)"
        guard signature != session.pushRegistration else { return }
        do {
            let enabled = try await api.registerPush(token: token, prefs: prefs)
            session.serverPushActive = enabled
            // Not set up on the server yet: ask again next time, in case it has been since.
            session.pushRegistration = enabled ? signature : nil
        } catch {
            // Keep the phone's own notifications and try again on the next refresh.
            session.serverPushActive = false
            session.pushRegistration = nil
        }
    }

    func scheduleBackgroundRefresh() {
        guard session.mode == .live else { return }
        let request = BGAppRefreshTaskRequest(identifier: Self.refreshTaskId)
        // iOS decides the real time; asking early lets it run as often as it allows.
        request.earliestBeginDate = Date(timeIntervalSinceNow: 15 * 60)
        try? BGTaskScheduler.shared.submit(request)

        let sync = BGProcessingTaskRequest(identifier: Self.syncTaskId)
        sync.requiresNetworkConnectivity = true
        sync.requiresExternalPower = false
        sync.earliestBeginDate = Date(timeIntervalSinceNow: 30 * 60)
        try? BGTaskScheduler.shared.submit(sync)
    }

    /// Stores what the server sent. Returns true when an account appeared that this phone has not
    /// seen (a partner just shared it), so the caller should fetch its full history.
    @discardableResult
    func merge(feed: FeedDTO, notify: Bool) -> Bool {
        if let household = feed.household {
            apply(household: household)
        }

        // The server sends every account this person may see. Anything else was made private.
        removeAccounts(notIn: Set(feed.accounts.map(\.id)))
        let existingAccounts = Dictionary(uniqueKeysWithValues: accounts().map { ($0.id, $0) })
        let hadCursor = session.syncCursor != nil
        let appeared = feed.accounts.contains { existingAccounts[$0.id] == nil }
        for dto in feed.accounts {
            let kind = AccountKind.fromPlaid(type: dto.type, subtype: dto.subtype)
            let current = dto.currentBalance ?? dto.availableBalance ?? 0
            if let account = existingAccounts[dto.id] {
                account.ownerId = dto.ownerMemberId
                account.name = dto.name
                account.mask = dto.mask
                account.institution = dto.institution
                account.kindRaw = kind.rawValue
                account.subtype = dto.subtype
                account.currentBalance = current
                account.availableBalance = dto.availableBalance
                account.isJoint = dto.isJoint
                account.shareRequested = dto.shareRequested ?? dto.isJoint
                account.updatedAt = .now
            } else {
                let account = BankAccount(id: dto.id, ownerId: dto.ownerMemberId, name: dto.name, mask: dto.mask, institution: dto.institution,
                                          kind: kind, subtype: dto.subtype, currentBalance: current, availableBalance: dto.availableBalance, isJoint: dto.isJoint)
                account.shareRequested = dto.shareRequested ?? dto.isJoint
                context.insert(account)
            }
        }

        let allTxns = (try? context.fetch(FetchDescriptor<Txn>())) ?? []
        var existingTxns = Dictionary(uniqueKeysWithValues: allTxns.map { ($0.id, $0) })
        // Pending charges already announced; their posted copies arrive under new ids and stay quiet.
        let announcedPending = allTxns.filter(\.pending)
        var activity: [Txn] = []
        for dto in feed.transactions {
            let date = WireDates.day(dto.date) ?? .now
            let merchant = dto.merchantName.flatMap { $0.isEmpty ? nil : $0 } ?? MerchantNormalizer.displayName(dto.name)
            let category = Categories.fromPlaid(primary: dto.categoryPrimary, detailed: dto.categoryDetailed)
            if let txn = existingTxns[dto.id] {
                txn.accountId = dto.accountId
                txn.amount = dto.amount
                txn.date = date
                txn.rawName = dto.name
                txn.merchant = merchant
                txn.category = category
                txn.pending = dto.pending
                txn.reviewed = dto.reviewed
                txn.isRemoved = dto.removed
                txn.splitPercent = dto.splitPercent
                txn.settled = dto.settled ?? false
            } else if !dto.removed {
                let txn = Txn(id: dto.id, accountId: dto.accountId, amount: dto.amount, date: date, rawName: dto.name,
                              merchant: merchant, category: category, pending: dto.pending, reviewed: dto.reviewed)
                txn.splitPercent = dto.splitPercent
                txn.settled = dto.settled ?? false
                context.insert(txn)
                existingTxns[dto.id] = txn
                if !dto.pending, announcedPending.contains(where: { Self.isPostedCopy(txn, of: $0) }) { continue }
                activity.append(txn)
            }
        }
        if notify, hadCursor {
            postActivity(activity)
        }

        let allMessages = (try? context.fetch(FetchDescriptor<ThreadMessage>())) ?? []
        let knownMessageIds = Set(allMessages.map(\.id))
        for dto in feed.messages where !knownMessageIds.contains(dto.id) {
            let created = WireDates.timestamp(dto.createdAt) ?? .now
            context.insert(ThreadMessage(id: dto.id, transactionId: dto.transactionId, authorId: dto.memberId, body: dto.body, createdAt: created))
            guard let txn = existingTxns[dto.transactionId] else { continue }
            txn.messageCount += 1
            txn.lastMessageAt = max(txn.lastMessageAt ?? created, created)
            if dto.memberId != session.myId, openThreadId != dto.transactionId {
                txn.unreadCount += 1
                // Only messages sent since the last sync; a first sync brings old conversations.
                if notify, session.notifyMessages, !session.serverPushActive, let lastSync = session.lastSyncAt, created > lastSync.addingTimeInterval(-120) {
                    NotificationService.shared.post(id: "msg-\(dto.id)",
                                                    title: "\(name(forPerson: dto.memberId)) on \(txn.merchant)",
                                                    body: dto.body,
                                                    transactionId: txn.id)
                }
            }
        }

        session.syncCursor = feed.serverTime
        try? context.save()
        revision += 1
        return hadCursor && appeared
    }

    /// A push for each new charge or deposit, mine or my partner's, as Settings allows.
    /// Only news: never history from a freshly linked account, and at most three per sync with the
    /// rest summed up in one. Transfers and payments (Cash App, Zelle, moves between accounts)
    /// notify unless Settings turns them off.
    private func postActivity(_ new: [Txn]) {
        // The server pushes these itself when it can, the moment the bank reports them.
        guard session.mode == .live, !session.serverPushActive, session.notifyMyActivity || session.notifyPartnerActivity else { return }
        let calendar = Calendar.current
        let owners = Dictionary(accounts().map { ($0.id, $0.ownerId) }, uniquingKeysWith: { first, _ in first })
        let fresh = new.filter { txn -> Bool in
            guard txn.category != "Transfer" || session.notifyTransfers, let owner = owners[txn.accountId] else { return false }
            guard let firstSeen = session.accountsFirstSeen[txn.accountId],
                  let firstNewDay = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: firstSeen)) else { return false }
            guard txn.date >= firstNewDay, Date.now.timeIntervalSince(txn.date) <= 3 * 86_400 else { return false }
            return owner == session.myId ? session.notifyMyActivity : (session.jointEnabled && session.notifyPartnerActivity)
        }
        .sorted { $0.date > $1.date }
        for txn in fresh.prefix(3) {
            let mine = owners[txn.accountId] == session.myId
            let who = mine ? "You" : (session.partnerName?.split(separator: " ").first.map(String.init) ?? "Your partner")
            let title: String
            if txn.amount < 0 {
                title = "\(who) got \(Money.format(-txn.amount))"
            } else {
                title = "\(who) spent \(Money.format(txn.amount))"
            }
            let body = txn.amount < 0 ? "From \(txn.merchant)" : "At \(txn.merchant) · \(txn.category)"
            NotificationService.shared.post(id: "activity-\(txn.id)", title: title, body: body, transactionId: txn.id,
                                            thread: mine ? "activity-mine" : "activity-partner")
        }
        if fresh.count > 3 {
            NotificationService.shared.post(id: "activity-more-\(Int(Date.now.timeIntervalSince1970))",
                                            title: "\(fresh.count - 3) more transactions", body: "Open WAMU to see them.", thread: "activity-mine")
        }
    }

    /// The posted version of a pending charge: same account and amount, a few days apart.
    static func isPostedCopy(_ posted: Txn, of pending: Txn) -> Bool {
        posted.accountId == pending.accountId && abs(posted.amount - pending.amount) < 0.005
            && abs(posted.date.timeIntervalSince(pending.date)) <= 7 * 86_400
    }

    /// Drops accounts this person can no longer see, with their transactions, threads and alerts.
    private func removeAccounts(notIn keep: Set<String>) {
        let gone = ((try? context.fetch(FetchDescriptor<BankAccount>())) ?? []).filter { !keep.contains($0.id) }
        guard !gone.isEmpty else { return }
        let goneIds = Set(gone.map(\.id))
        let txns = ((try? context.fetch(FetchDescriptor<Txn>())) ?? []).filter { goneIds.contains($0.accountId) }
        let txnIds = Set(txns.map(\.id))
        for message in (try? context.fetch(FetchDescriptor<ThreadMessage>())) ?? [] where txnIds.contains(message.transactionId) {
            context.delete(message)
        }
        for alert in (try? context.fetch(FetchDescriptor<StoredAlert>())) ?? [] {
            if let id = alert.transactionId, txnIds.contains(id) { context.delete(alert); continue }
            if let id = alert.accountId, goneIds.contains(id) { context.delete(alert) }
        }
        txns.forEach(context.delete)
        gone.forEach(context.delete)
    }

    // MARK: - Sharing

    /// Turns the joint view on or off. Off keeps every account on this phone private: nothing of
    /// yours reaches your partner, and their accounts leave this phone.
    func setJointView(_ enabled: Bool) async {
        session.jointEnabled = enabled
        switch session.mode {
        case .live:
            do {
                apply(household: try await api.setSharing(enabled))
                await refresh()
            } catch {
                session.jointEnabled = !enabled
                errorMessage = error.localizedDescription
            }
        case .demo:
            reseedDemo()
        case .onboarding:
            break
        }
    }

    /// The sample household follows the same rule: with the joint view off only your own accounts exist.
    private func reseedDemo() {
        let name = session.myName
        let partnerName = session.partnerName ?? "Jordan"
        clearLocalData()
        SampleData.seed(into: context, myName: name, partnerName: partnerName)
        if !session.jointEnabled {
            for account in accounts() {
                account.isJoint = false
                account.shareRequested = false
            }
            removeAccounts(notIn: Set(accounts().filter { $0.ownerId == session.myId }.map(\.id)))
        }
        try? context.save()
        revision += 1
        evaluateAlerts(notify: false)
    }

    // MARK: - Alerts

    /// Runs the on-device engines and stores new alerts. Returns the ids of forecast alerts whose
    /// notification waits for the AI wording (see `writeForecastAlerts`).
    @discardableResult
    func evaluateAlerts(notify: Bool) -> [String] {
        var deferred: [String] = []
        let preferences = AlertPreferences(lowBalanceThreshold: session.lowBalanceThreshold,
                                           depositsEnabled: session.notifyDeposits,
                                           depositMinimum: session.depositMinimum,
                                           partnerName: session.partnerName)
        let snapshots = accountSnapshots()
        recordNewAccounts(snapshots)
        let results = AlertEngine(preferences: preferences).evaluate(accounts: snapshots, transactions: transactions().map(\.snapshot))
        let stored = (try? context.fetch(FetchDescriptor<StoredAlert>())) ?? []
        let knownIds = Set(stored.map(\.id))
        let activeIds = Set(results.map(\.id))
        let groupWindow: TimeInterval = 5 * 86_400
        var fresh: [SmartAlert] = []
        for alert in results where !knownIds.contains(alert.id) {
            let record = StoredAlert(alert: alert)
            // A pending deposit that posts arrives as a new transaction. Replace the earlier card
            // quietly instead of pinging twice for the same money.
            if let key = alert.groupKey,
               let earlier = stored.first(where: { $0.groupKey == key && $0.id != alert.id && Date.now.timeIntervalSince($0.createdAt) < groupWindow }) {
                record.createdAt = earlier.createdAt
                record.isRead = earlier.isRead
                record.isDismissed = earlier.isDismissed
                earlier.isDismissed = true
                context.insert(record)
                continue
            }
            context.insert(record)
            let allowed = alert.kind == .deposit ? session.notifyDeposits : session.notifyAlerts
            if allowed { fresh.append(alert) }
        }

        // Only news notifies: charges after an account was linked, and forecasts once there is
        // enough history to trust them. Everything else waits quietly in the Alerts list.
        if notify, session.mode == .live {
            let gate = NotificationGate(accountsFirstSeen: session.accountsFirstSeen)
            let picked = gate.select(fresh)
            for alert in picked.send {
                if alert.kind == .overdraftRisk || alert.kind == .lowBalance {
                    deferred.append(alert.id)
                } else {
                    NotificationService.shared.post(id: alert.id, title: alert.title, body: alert.body, transactionId: alert.transactionId,
                                                    urgent: alert.urgent, thread: alert.kind == .deposit ? "deposits" : "alerts")
                }
            }
            if picked.heldBack > 0 {
                let noun = picked.heldBack == 1 ? "alert" : "alerts"
                NotificationService.shared.post(id: "more-\(Int(Date.now.timeIntervalSince1970))", title: "\(picked.heldBack) more \(noun)",
                                                body: "Open WAMU to see them.", thread: "alerts")
            }
        }

        // Forecast-style alerts that no longer apply, and deposits older than a couple of days, are retired automatically.
        let retirable: Set<SmartAlertKind> = [.overdraftRisk, .lowBalance, .upcomingBill, .deposit]
        for old in stored where !activeIds.contains(old.id) && retirable.contains(old.kind) {
            old.isDismissed = true
        }
        try? context.save()
        revision += 1
        return deferred
    }

    /// Notes when each account first shows up, so its back history is never treated as news.
    private func recordNewAccounts(_ snapshots: [AccountSnapshot]) {
        var seen = session.accountsFirstSeen
        var changed = false
        for account in snapshots where seen[account.id] == nil {
            seen[account.id] = .now
            changed = true
        }
        if changed { session.accountsFirstSeen = seen }
    }

    /// Has the server's AI model rewrite overdraft and low-balance alerts in plain words, with the
    /// exact day and a concrete fix, then sends any notifications that were waiting on it.
    /// The maths stays on the phone; if the AI is unavailable the on-device wording is used.
    func writeForecastAlerts(notifying ids: [String]) async {
        let pending = Set(ids)
        let candidates = activeAlerts().filter {
            ($0.kind == .overdraftRisk || $0.kind == .lowBalance) && ($0.isAIWritten == false || pending.contains($0.id))
        }
        guard !candidates.isEmpty else { return }
        let snaps = accountSnapshots()
        let forecasts = OverdraftForecaster(warningThreshold: session.lowBalanceThreshold)
            .forecast(accounts: snaps, transactions: transactions().map(\.snapshot))
        var aiCalls = 0
        for alert in candidates {
            if session.mode == .live, alert.isAIWritten == false, aiCalls < 3,
               let accountId = alert.accountId,
               let forecast = forecasts.first(where: { $0.accountId == accountId }),
               let account = snaps.first(where: { $0.id == accountId }) {
                aiCalls += 1
                let brief = ForecastBriefRequest.make(forecast: forecast, account: account, allAccounts: snaps,
                                                      threshold: session.lowBalanceThreshold, partnerName: session.partnerName)
                if let insight = try? await api.forecastInsight(brief) {
                    alert.title = insight.headline
                    alert.body = insight.notificationBody
                    alert.isAIWritten = true
                    try? context.save()
                    revision += 1
                }
            }
            if pending.contains(alert.id), session.notifyAlerts {
                NotificationService.shared.post(id: alert.id, title: alert.title, body: alert.body, transactionId: alert.transactionId,
                                                urgent: alert.urgent, thread: "alerts")
            }
        }
    }

    func activeAlerts() -> [StoredAlert] {
        let descriptor = FetchDescriptor<StoredAlert>(predicate: #Predicate { $0.isDismissed == false }, sortBy: [SortDescriptor(\.createdAt, order: .reverse)])
        let alerts = (try? context.fetch(descriptor)) ?? []
        return alerts.sorted { lhs, rhs in
            if lhs.urgent != rhs.urgent { return lhs.urgent }
            if lhs.kind.priority != rhs.kind.priority { return lhs.kind.priority < rhs.kind.priority }
            return lhs.createdAt > rhs.createdAt
        }
    }

    func dismiss(_ alert: StoredAlert) {
        alert.isDismissed = true
        try? context.save()
        revision += 1
    }

    // MARK: - Threads & review

    func send(message: String, on txn: Txn) async {
        let text = message.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        let local = ThreadMessage(id: "local-\(UUID().uuidString)", transactionId: txn.id, authorId: session.myId, body: text,
                                  createdAt: .now, isPendingUpload: session.mode == .live)
        context.insert(local)
        txn.messageCount += 1
        txn.lastMessageAt = local.createdAt
        try? context.save()
        revision += 1
        guard session.mode == .live else { return }
        await upload(local)
    }

    private func upload(_ message: ThreadMessage) async {
        do {
            let saved = try await api.post(message: message.body, transactionId: message.transactionId)
            // Swap the local placeholder for the server copy so the next feed merge does not duplicate it.
            context.delete(message)
            context.insert(ThreadMessage(id: saved.id, transactionId: saved.transactionId, authorId: saved.memberId, body: saved.body,
                                         createdAt: WireDates.timestamp(saved.createdAt) ?? .now))
            try? context.save()
            revision += 1
        } catch {
            errorMessage = "Message saved. It will send when you are back online."
        }
    }

    private func flushPendingMessages() async {
        let descriptor = FetchDescriptor<ThreadMessage>(predicate: #Predicate { $0.isPendingUpload == true })
        for message in (try? context.fetch(descriptor)) ?? [] {
            await upload(message)
        }
    }

    func markThreadRead(_ txn: Txn) {
        guard txn.unreadCount > 0 else { return }
        txn.unreadCount = 0
        try? context.save()
        revision += 1
    }

    func setReviewed(_ reviewed: Bool, txn: Txn) async {
        txn.reviewed = reviewed
        try? context.save()
        revision += 1
        guard session.mode == .live else { return }
        do {
            try await api.setReviewed(reviewed, transactionId: txn.id)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: - Together

    /// Every split transaction plus joint-account spending, as the Together ledger sees it.
    func ledger() -> SplitLedger {
        let owners = ownershipMap()
        let entries = transactions()
            .filter { $0.splitPercent != nil }
            .map { LedgerEntry(id: $0.id, amount: $0.amount, date: $0.date, payer: owners[$0.accountId] ?? .joint,
                               splitPercent: $0.splitPercent, settled: $0.settled) }
        return SplitLedger(entries: entries)
    }

    /// Shares a transaction with your partner (`percent` is what the other person owes) or stops sharing it.
    func setSplit(_ percent: Int?, txn: Txn) async {
        txn.splitPercent = percent
        txn.settled = false
        try? context.save()
        revision += 1
        guard session.mode == .live else { return }
        do {
            try await api.setSplit(percent, transactionId: txn.id)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Marks everything split so far as paid back.
    func settleUp() async {
        for txn in transactions() where txn.splitPercent != nil && !txn.settled {
            txn.settled = true
        }
        try? context.save()
        revision += 1
        guard session.mode == .live else { return }
        do {
            try await api.settleUp()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: - Profile

    /// Saves your color and photo. The photo is shrunk to a small JPEG before it leaves the phone.
    func updateProfile(color: String? = nil, photo: Data? = nil, clearPhoto: Bool = false) async {
        let jpeg = photo.flatMap(ProfilePhoto.thumbnail)
        if let me {
            if let color { me.colorHex = color }
            if clearPhoto { me.avatarData = nil } else if let jpeg { me.avatarData = jpeg }
        }
        if let color { session.myColorHex = color }
        try? context.save()
        revision += 1
        guard session.mode == .live else { return }
        do {
            let household = try await api.updateProfile(ProfileRequest(color: color, avatar: jpeg?.base64EncodedString(), clearAvatar: clearPhoto))
            if let household { apply(household: household) }
            try? context.save()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Shares one of your accounts with your partner, or makes it private again. Only the owner can.
    func setJoint(_ isJoint: Bool, account: BankAccount) async {
        guard account.ownerId == session.myId else { return }
        account.shareRequested = isJoint
        account.isJoint = isJoint && session.jointEnabled
        try? context.save()
        revision += 1
        guard session.mode == .live else { return }
        do {
            try await api.setJoint(isJoint, accountId: account.id)
            await refresh()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// The transaction an alert points at, if any.
    func flaggedTransactionIds() -> Set<String> {
        Set(activeAlerts().compactMap(\.transactionId))
    }
}
