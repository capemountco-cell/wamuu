import XCTest
@testable import WamuCore

final class NotificationGateTests: XCTestCase {
    private let cal = Fixture.calendar
    private let now = Fixture.now

    private func alert(_ kind: SmartAlertKind, account: String = "chk", event: Date? = nil) -> SmartAlert {
        SmartAlert(id: UUID().uuidString, kind: kind, title: "t", body: "b", accountId: account, eventDate: event)
    }

    func testFreshlyLinkedHistoryNeverNotifies() {
        let gate = NotificationGate(accountsFirstSeen: ["chk": now.addingTimeInterval(-60)], calendar: cal)
        XCTAssertFalse(gate.allows(alert(.unusualCharge, event: Fixture.daysAgo(1)), now: now))
        XCTAssertFalse(gate.allows(alert(.deposit, event: now), now: now), "same-day history is not news")
        XCTAssertFalse(gate.allows(alert(.overdraftRisk), now: now), "forecasts wait for enough history")
    }

    func testChargesAfterLinkingNotify() {
        let linked = Fixture.daysAgo(5)
        let gate = NotificationGate(accountsFirstSeen: ["chk": linked], calendar: cal)
        XCTAssertTrue(gate.allows(alert(.duplicateCharge, event: Fixture.daysAgo(1)), now: now))
        XCTAssertTrue(gate.allows(alert(.overdraftRisk), now: now))
        XCTAssertFalse(gate.allows(alert(.unusualCharge, event: Fixture.daysAgo(4)), now: now), "older than 3 days")
        XCTAssertFalse(gate.allows(alert(.unusualCharge, account: "new"), now: now), "unknown account")
    }

    func testCapsNotificationsPerSync() {
        let gate = NotificationGate(accountsFirstSeen: ["chk": Fixture.daysAgo(10)], maxPerSync: 3, calendar: cal)
        let alerts = (0..<5).map { _ in alert(.unusualCharge, event: Fixture.daysAgo(1)) } + [alert(.overdraftRisk)]
        let picked = gate.select(alerts, now: now)
        XCTAssertEqual(picked.send.count, 3)
        XCTAssertEqual(picked.heldBack, 3)
        XCTAssertEqual(picked.send.first?.kind, .overdraftRisk)
    }

    func testTransfersAreNotUnusualCharges() {
        let txns = [
            Fixture.txn("Zelle To Breana", 200, Fixture.daysAgo(40), category: "Transfer"),
            Fixture.txn("Zelle To Breana", 210, Fixture.daysAgo(30), category: "Transfer"),
            Fixture.txn("Zelle To Breana", 215, Fixture.daysAgo(20), category: "Transfer"),
            Fixture.txn("Zelle To Breana", 1299.50, Fixture.daysAgo(1), category: "Transfer"),
        ]
        XCTAssertTrue(AnomalyDetector().detect(in: txns, now: now).isEmpty)
    }

    func testOverdraftBodyNamesBothDaysClearly() {
        let tomorrow = cal.date(byAdding: .day, value: 1, to: now)!
        let later = cal.date(byAdding: .day, value: 14, to: now)!
        let body = AlertEngine.overdraftBody(overdrawDay: tomorrow, lowest: -216.20, lowestDate: later, now: now, calendar: cal)
        XCTAssertEqual(body, "Upcoming bills could take it below zero tomorrow (Sat, Mar 21), down to -$216.20 by Fri, Apr 3.")
    }
}
