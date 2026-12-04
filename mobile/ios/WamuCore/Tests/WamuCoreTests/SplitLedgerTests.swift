import XCTest
@testable import WamuCore

final class SplitLedgerTests: XCTestCase {
    func testBalanceAddsWhatPartnerOwesAndSubtractsWhatIOwe() {
        let ledger = SplitLedger(entries: [
            LedgerEntry(id: "a", amount: 96.30, date: Fixture.now, payer: .mine, splitPercent: 50),
            LedgerEntry(id: "b", amount: 1800, date: Fixture.now, payer: .partner, splitPercent: 50),
            LedgerEntry(id: "c", amount: 155.67, date: Fixture.now, payer: .mine, splitPercent: 60),
            LedgerEntry(id: "d", amount: 40, date: Fixture.now, payer: .joint, splitPercent: 50),
            LedgerEntry(id: "e", amount: 30, date: Fixture.now, payer: .mine, splitPercent: nil),
            LedgerEntry(id: "f", amount: 500, date: Fixture.now, payer: .mine, splitPercent: 50, settled: true),
        ])
        // 48.15 - 900 + 93.402 = -758.448
        XCTAssertEqual(ledger.balance, -758.45, accuracy: 0.001)
        XCTAssertEqual(ledger.unsettled.map(\.id), ["a", "b", "c"])
    }

    func testRefundReducesWhatIsOwed() {
        let ledger = SplitLedger(entries: [
            LedgerEntry(id: "a", amount: 200, date: Fixture.now, payer: .mine, splitPercent: 50),
            LedgerEntry(id: "b", amount: -60, date: Fixture.now, payer: .mine, splitPercent: 50),
        ])
        XCTAssertEqual(ledger.balance, 70)
    }

    func testPaidThisMonthIgnoresOtherMonthsAndJoint() {
        let lastMonth = Fixture.calendar.date(byAdding: .month, value: -1, to: Fixture.now)!
        let ledger = SplitLedger(entries: [
            LedgerEntry(id: "a", amount: 60, date: Fixture.now, payer: .mine, splitPercent: 50),
            LedgerEntry(id: "b", amount: 40, date: Fixture.now, payer: .partner, splitPercent: 50),
            LedgerEntry(id: "c", amount: 999, date: lastMonth, payer: .partner, splitPercent: 50),
            LedgerEntry(id: "d", amount: 999, date: Fixture.now, payer: .joint, splitPercent: 50),
        ])
        let paid = ledger.paidThisMonth(now: Fixture.now, calendar: Fixture.calendar)
        XCTAssertEqual(paid.mine, 60)
        XCTAssertEqual(paid.partner, 40)
        XCTAssertEqual(ledger.myShareOfPaying(now: Fixture.now, calendar: Fixture.calendar), 0.6, accuracy: 0.0001)
        XCTAssertEqual(SplitLedger(entries: []).myShareOfPaying(), 0.5)
    }

    func testPaletteNeverGivesBothPeopleTheSameColor() {
        let same = PersonPalette.resolve(mine: "#3730A3", partner: "#3730A3")
        XCTAssertNotEqual(same.mine, same.partner)
        XCTAssertEqual(same.mine.hex, "#3730A3")
        let defaults = PersonPalette.resolve(mine: nil, partner: nil)
        XCTAssertEqual(defaults.mine.name, "Pink")
        XCTAssertEqual(defaults.partner.name, "Indigo")
        XCTAssertEqual(PersonPalette.resolve(mine: "#0f766e", partner: "#C2186B").partner.name, "Pink")
    }
}
