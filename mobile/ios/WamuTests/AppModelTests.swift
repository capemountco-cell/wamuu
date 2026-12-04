import SwiftData
import XCTest
import WamuCore
@testable import Wamu

@MainActor
final class AppModelTests: XCTestCase {
    private func makeModel() -> AppModel {
        let defaults = UserDefaults(suiteName: "wamu-tests-\(UUID().uuidString)")!
        let session = Session(defaults: defaults)
        return AppModel(session: session, inMemory: true)
    }

    func testSampleHouseholdRaisesSmartAlerts() {
        let model = makeModel()
        model.session.jointEnabled = true
        model.startDemo(name: "Jordan", partnerName: "Sam")

        XCTAssertEqual(model.session.mode, .demo)
        XCTAssertEqual(model.people().count, 2)
        XCTAssertEqual(model.accounts().count, 6)
        XCTAssertGreaterThan(model.transactions().count, 100)

        let kinds = Set(model.activeAlerts().map(\.kind))
        XCTAssertTrue(kinds.contains(.overdraftRisk), "rent should push joint checking below zero")
        XCTAssertTrue(kinds.contains(.duplicateCharge))
        XCTAssertTrue(kinds.contains(.priceIncrease))
        XCTAssertTrue(kinds.contains(.newSubscription))
        XCTAssertTrue(kinds.contains(.deposit), "the Amazon refund two days ago should notify as money in")
        XCTAssertEqual(model.activeAlerts().first?.kind, .overdraftRisk)
    }

    func testDemoMessagesAndReviewStayLocal() async {
        let model = makeModel()
        model.startDemo(name: "Jordan", partnerName: "Sam")
        guard let txn = model.transactions().first else { return XCTFail("no transactions") }
        let before = txn.messageCount

        await model.send(message: "Is this ours?", on: txn)
        XCTAssertEqual(txn.messageCount, before + 1)
        XCTAssertEqual(model.messages(for: txn.id).last?.body, "Is this ours?")
        XCTAssertEqual(model.messages(for: txn.id).last?.isPendingUpload, false)

        await model.setReviewed(true, txn: txn)
        XCTAssertTrue(txn.reviewed)
    }

    func testMergeFeedBuildsHouseholdAndCountsUnread() {
        let model = makeModel()
        model.session.myId = "me"
        let feed = FeedDTO(
            household: HouseholdDTO(id: "h1", inviteCode: "ABC234", members: [MemberDTO(id: "me", name: "Jordan"), MemberDTO(id: "p", name: "Sam")]),
            accounts: [
                AccountDTO(id: "a1", ownerMemberId: "me", name: "Everyday Checking", mask: "1234", institution: "Chase", type: "depository", subtype: "checking", currentBalance: 500, availableBalance: 450, isJoint: false),
                AccountDTO(id: "a2", ownerMemberId: "p", name: "Sapphire", mask: "9999", institution: "Chase", type: "credit", subtype: "credit card", currentBalance: 300, availableBalance: nil, isJoint: true),
            ],
            transactions: [
                TransactionDTO(id: "t1", accountId: "a1", amount: 12.5, date: "2026-03-01", name: "STARBUCKS 123", merchantName: nil, categoryPrimary: "FOOD_AND_DRINK", categoryDetailed: "FOOD_AND_DRINK_COFFEE", pending: false, reviewed: false, removed: false),
                TransactionDTO(id: "t2", accountId: "a2", amount: 80, date: "2026-03-02", name: "WHOLEFDS", merchantName: "Whole Foods", categoryPrimary: "FOOD_AND_DRINK", categoryDetailed: "FOOD_AND_DRINK_GROCERIES", pending: true, reviewed: true, removed: false),
            ],
            messages: [
                MessageDTO(id: "m1", transactionId: "t1", memberId: "p", body: "Coffee again?", createdAt: "2026-03-01T10:00:00.123456+00:00"),
                MessageDTO(id: "m2", transactionId: "t1", memberId: "me", body: "Guilty", createdAt: "2026-03-01T10:01:00+00:00"),
            ],
            serverTime: "2026-03-02T12:00:00Z"
        )

        model.merge(feed: feed, notify: false)

        XCTAssertEqual(model.session.partnerName, "Sam")
        XCTAssertEqual(model.session.inviteCode, "ABC234")
        XCTAssertEqual(model.session.syncCursor, "2026-03-02T12:00:00Z")
        XCTAssertEqual(model.accounts().count, 2)
        let checking = model.account(id: "a1")
        XCTAssertEqual(checking?.kind, .checking)
        XCTAssertEqual(checking.map { model.ownership(of: $0) }, .mine)
        XCTAssertEqual(model.account(id: "a2").map { model.ownership(of: $0) }, .joint)
        XCTAssertEqual(model.account(id: "a2")?.signedBalance, -300)

        let coffee = model.transaction(id: "t1")
        XCTAssertEqual(coffee?.merchant, "Starbucks")
        XCTAssertEqual(coffee?.category, "Dining")
        XCTAssertEqual(coffee?.messageCount, 2)
        XCTAssertEqual(coffee?.unreadCount, 1, "only the partner's message is unread")
        XCTAssertEqual(model.transaction(id: "t2")?.category, "Groceries")
        XCTAssertEqual(model.transaction(id: "t2")?.reviewed, true)

        // Merging the same feed again must not duplicate messages.
        model.merge(feed: feed, notify: false)
        XCTAssertEqual(model.messages(for: "t1").count, 2)
        XCTAssertEqual(model.transaction(id: "t1")?.messageCount, 2)

        // A removal from the bank hides the transaction.
        var removal = feed
        removal.transactions = [TransactionDTO(id: "t1", accountId: "a1", amount: 12.5, date: "2026-03-01", name: "STARBUCKS 123", merchantName: nil, categoryPrimary: nil, categoryDetailed: nil, pending: false, reviewed: false, removed: true)]
        removal.messages = []
        model.merge(feed: removal, notify: false)
        XCTAssertFalse(model.transactions().contains { $0.id == "t1" })
    }

    func testBillScheduleMarksPaidAndUpcoming() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        func day(_ d: Int) -> Date { calendar.date(from: DateComponents(year: 2026, month: 3, day: d, hour: 12))! }
        let sub = DetectedSubscription(merchantKey: "netflix", merchant: "Netflix", category: "Subscriptions", amount: 15.49, previousAmount: 15.49,
                                       cadence: .monthly, lastCharged: day(5), nextExpected: calendar.date(byAdding: .month, value: 1, to: day(5))!,
                                       occurrences: 3, accountId: "a")
        let weekly = DetectedSubscription(merchantKey: "box", merchant: "Farm Box", category: "Groceries", amount: 20, previousAmount: 20,
                                          cadence: .weekly, lastCharged: day(16), nextExpected: day(23), occurrences: 4, accountId: "a")
        let month = calendar.dateInterval(of: .month, for: day(10))!
        let items = BillSchedule.occurrences(of: [sub, weekly], in: month, today: day(20), calendar: calendar)
        let netflix = items.filter { $0.subscription.merchant == "Netflix" }
        XCTAssertEqual(netflix.count, 1)
        XCTAssertEqual(netflix.first?.isPaid, true)
        let box = items.filter { $0.subscription.merchant == "Farm Box" }
        XCTAssertEqual(box.map { calendar.component(.day, from: $0.date) }, [2, 9, 16, 23, 30])
        XCTAssertEqual(box.filter(\.isPaid).count, 3)
    }

    func testDemoStartsPrivateUntilJointViewIsOn() async {
        let model = makeModel()
        model.startDemo(name: "Jordan", partnerName: "Sam")
        XCTAssertFalse(model.session.jointEnabled, "joint view is off by default")
        XCTAssertFalse(model.accounts().isEmpty)
        XCTAssertTrue(model.accounts().allSatisfy { $0.ownerId == model.session.myId }, "only your own accounts")
        XCTAssertTrue(model.accounts().allSatisfy { !$0.isJoint }, "nothing is shared")
        let mine = Set(model.accounts().map(\.id))
        XCTAssertTrue(model.transactions().allSatisfy { mine.contains($0.accountId) })

        await model.setJointView(true)
        XCTAssertEqual(model.accounts().count, 6)
        XCTAssertTrue(model.accounts().contains { $0.isJoint })
    }

    func testAccountMadePrivateLeavesThePartnersPhone() {
        let model = makeModel()
        model.session.myId = "me"
        func feed(_ accounts: [AccountDTO], _ txns: [TransactionDTO]) -> FeedDTO {
            FeedDTO(household: nil, accounts: accounts, transactions: txns, messages: [], serverTime: "2026-03-10T10:00:00Z")
        }
        let mine = AccountDTO(id: "a1", ownerMemberId: "me", name: "Checking", type: "depository", subtype: "checking", currentBalance: 500, isJoint: false)
        let theirs = AccountDTO(id: "a2", ownerMemberId: "p", name: "Their card", type: "credit", subtype: "credit card", currentBalance: 300, isJoint: true)
        let txn = TransactionDTO(id: "t2", accountId: "a2", amount: 12, date: "2026-03-09", name: "Cafe", merchantName: "Cafe", categoryPrimary: "FOOD_AND_DRINK", categoryDetailed: nil, pending: false, reviewed: false, removed: false)
        XCTAssertFalse(model.merge(feed: feed([mine, theirs], [txn]), notify: false), "first sync has no cursor yet")
        XCTAssertEqual(model.accounts().count, 2)

        model.merge(feed: feed([mine], []), notify: false)
        XCTAssertEqual(model.accounts().map(\.id), ["a1"])
        XCTAssertNil(model.transaction(id: "t2"), "the partner's transactions go with the account")

        XCTAssertTrue(model.merge(feed: feed([mine, theirs], []), notify: false), "a newly shared account asks for its full history")
    }

    func testSignOutClearsEverything() async {
        let model = makeModel()
        model.startDemo(name: "Jordan", partnerName: "Sam")
        await model.signOut()
        XCTAssertEqual(model.session.mode, .onboarding)
        XCTAssertTrue(model.transactions().isEmpty)
        XCTAssertTrue(model.accounts().isEmpty)
        XCTAssertTrue(model.people().isEmpty)
    }

    func testDemoTogetherLedgerSplitsAndSettles() async {
        let model = makeModel()
        model.session.jointEnabled = true
        model.startDemo(name: "Jordan", partnerName: "Sam")
        let ledger = model.ledger()
        XCTAssertFalse(ledger.unsettled.isEmpty, "the sample household should have shared costs to settle")
        XCTAssertNotEqual(ledger.balance, 0)

        guard let txn = model.transactions().first(where: {
            $0.splitPercent == nil && $0.amount > 0 && model.ownership(ofTransaction: $0) != .joint
        }) else {
            return XCTFail("no personal purchase to split")
        }
        let before = model.ledger().balance
        await model.setSplit(50, txn: txn)
        let expected = model.ownership(ofTransaction: txn) == .mine ? txn.amount / 2 : -txn.amount / 2
        XCTAssertEqual(model.ledger().balance - before, expected, accuracy: 0.011)

        await model.settleUp()
        XCTAssertEqual(model.ledger().balance, 0)
        XCTAssertTrue(model.ledger().unsettled.isEmpty)
    }

    func testProfileColorAndPhotoFromHousehold() {
        let model = makeModel()
        model.session.myId = "me"
        model.session.mode = .live
        let photo = Data([0xFF, 0xD8, 0xFF, 0xE0]).base64EncodedString()
        let feed = FeedDTO(
            household: HouseholdDTO(id: "h1", inviteCode: "ABC234", members: [
                MemberDTO(id: "me", name: "Jordan", color: "#0F766E", avatar: nil),
                MemberDTO(id: "p", name: "Sam", color: "#0F766E", avatar: photo),
            ]),
            accounts: [], transactions: [], messages: [], serverTime: "2026-12-03T10:00:00Z")
        model.merge(feed: feed, notify: false)
        XCTAssertEqual(model.session.myColorHex, "#0F766E")
        XCTAssertNotNil(model.partner?.avatarData)
        let colors = PersonPalette.resolve(mine: model.session.myColorHex, partner: model.session.partnerColorHex)
        XCTAssertNotEqual(colors.mine, colors.partner, "both people picking teal must still look different")
    }
}
