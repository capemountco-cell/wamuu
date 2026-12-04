import XCTest
@testable import WamuCore

final class SubscriptionDetectorTests: XCTestCase {
    let detector = SubscriptionDetector(calendar: Fixture.calendar)

    func testDetectsMonthlySubscription() {
        let txns = [
            Fixture.txn("NETFLIX.COM", 15.49, Fixture.date(2026, 1, 5)),
            Fixture.txn("NETFLIX.COM", 15.49, Fixture.date(2026, 2, 5)),
            Fixture.txn("NETFLIX.COM", 15.49, Fixture.date(2026, 3, 5)),
        ]
        let subs = detector.detect(in: txns, now: Fixture.now)
        XCTAssertEqual(subs.count, 1)
        XCTAssertEqual(subs.first?.merchant, "Netflix")
        XCTAssertEqual(subs.first?.cadence, .monthly)
        XCTAssertEqual(subs.first?.nextExpected, Fixture.date(2026, 4, 5))
        XCTAssertEqual(subs.first?.occurrences, 3)
        XCTAssertFalse(subs.first?.hasPriceIncrease ?? true)
    }

    func testIgnoresIrregularShopping() {
        let txns = [
            Fixture.txn("Target", 54.10, Fixture.date(2026, 1, 2)),
            Fixture.txn("Target", 52.00, Fixture.date(2026, 1, 13)),
            Fixture.txn("Target", 51.25, Fixture.date(2026, 2, 28)),
        ]
        XCTAssertTrue(detector.detect(in: txns, now: Fixture.now).isEmpty)
    }

    func testFlagsPriceIncrease() {
        let txns = [
            Fixture.txn("Spotify USA", 10.99, Fixture.date(2026, 1, 10)),
            Fixture.txn("Spotify USA", 10.99, Fixture.date(2026, 2, 10)),
            Fixture.txn("Spotify USA", 11.99, Fixture.date(2026, 3, 10)),
        ]
        let sub = detector.detect(in: txns, now: Fixture.now).first
        XCTAssertEqual(sub?.hasPriceIncrease, true)
        XCTAssertEqual(sub?.previousAmount, 10.99)
    }

    func testDropsCancelledSubscriptions() {
        let txns = [
            Fixture.txn("Hulu", 7.99, Fixture.date(2025, 9, 1)),
            Fixture.txn("Hulu", 7.99, Fixture.date(2025, 10, 1)),
        ]
        XCTAssertTrue(detector.detect(in: txns, now: Fixture.now).isEmpty)
    }

    func testWeeklyCadenceAndMonthlyCost() {
        let txns = [Fixture.daysAgo(22), Fixture.daysAgo(15), Fixture.daysAgo(8), Fixture.daysAgo(1)].map { Fixture.txn("Farm Box", 20, $0) }
        let sub = detector.detect(in: txns, now: Fixture.now).first
        XCTAssertEqual(sub?.cadence, .weekly)
        XCTAssertEqual(sub?.monthlyCost ?? 0, 20 * 30 / 7, accuracy: 0.01)
    }
}
