import XCTest
@testable import WamuCore

final class DepositAlertTests: XCTestCase {
    private let accounts = [
        AccountSnapshot(id: "chk", name: "Everyday Checking", kind: .checking, currentBalance: 3200, availableBalance: 3100, ownership: .mine),
        AccountSnapshot(id: "pt", name: "Checking", kind: .checking, currentBalance: 900, ownership: .partner),
        AccountSnapshot(id: "joint", name: "Household", kind: .checking, currentBalance: 1500, ownership: .joint),
        AccountSnapshot(id: "card", name: "Sapphire", kind: .credit, currentBalance: -400, ownership: .mine),
    ]

    private func deposits(_ txns: [TransactionSnapshot], _ prefs: AlertPreferences = AlertPreferences(partnerName: "Sam Rivera")) -> [SmartAlert] {
        AlertEngine(preferences: prefs, calendar: Fixture.calendar)
            .evaluate(accounts: accounts, transactions: txns, now: Fixture.now)
            .filter { $0.kind == .deposit }
    }

    func testEveryRecentDepositAlertsByDefault() {
        let alerts = deposits([
            Fixture.txn("ACME CORP PAYROLL", -2450, Fixture.daysAgo(0), account: "chk", category: "Income"),
            Fixture.txn("Venmo", -18.50, Fixture.daysAgo(1), account: "chk"),
        ])
        XCTAssertEqual(alerts.count, 2)
        let payday = alerts.first { $0.title.hasPrefix("Payday") }
        XCTAssertNotNil(payday)
        XCTAssertTrue(payday?.body.contains("your Everyday Checking") ?? false)
        XCTAssertTrue(payday?.body.contains("$3,100.00") ?? false)
    }

    func testOldDepositsTransfersAndCardPaymentsAreIgnored() {
        let alerts = deposits([
            Fixture.txn("Payroll", -2450, Fixture.daysAgo(10), account: "chk", category: "Income"),
            Fixture.txn("Transfer from Sam", -1000, Fixture.daysAgo(0), account: "joint", category: "Transfer"),
            Fixture.txn("Payment Thank You", -400, Fixture.daysAgo(0), account: "card"),
        ])
        XCTAssertTrue(alerts.isEmpty)
    }

    func testRefundOnCardStillAlerts() {
        let alerts = deposits([Fixture.txn("Amazon Refund", -62.85, Fixture.daysAgo(0), account: "card", category: "Shopping")])
        XCTAssertEqual(alerts.first?.title, "$62.85 refund from Amazon")
    }

    func testPartnerDepositUsesTheirName() {
        let alerts = deposits([Fixture.txn("Northwind Health", -3100, Fixture.daysAgo(0), account: "pt", category: "Income")])
        XCTAssertTrue(alerts.first?.body.contains("Sam's Checking") ?? false)
    }

    func testMinimumAndToggle() {
        let txns = [
            Fixture.txn("Venmo", -18.50, Fixture.daysAgo(0), account: "chk"),
            Fixture.txn("Payroll", -2450, Fixture.daysAgo(0), account: "chk", category: "Income"),
        ]
        XCTAssertEqual(deposits(txns, AlertPreferences(depositMinimum: 100)).count, 1)
        XCTAssertTrue(deposits(txns, AlertPreferences(depositsEnabled: false)).isEmpty)
    }

    func testPendingAndPostedCopiesShareGroupKey() {
        var pending = Fixture.txn("ACME CORP PAYROLL", -2450, Fixture.daysAgo(1), account: "chk", category: "Income")
        pending.pending = true
        let posted = Fixture.txn("ACME CORP PAYROLL", -2450, Fixture.daysAgo(0), account: "chk", category: "Income")
        let first = deposits([pending]).first
        let second = deposits([posted]).first
        XCTAssertTrue(first?.body.contains("Pending") ?? false)
        XCTAssertNotEqual(first?.id, second?.id)
        XCTAssertEqual(first?.groupKey, second?.groupKey)
    }
}
