import XCTest
@testable import WamuCore

final class AnomalyDetectorTests: XCTestCase {
    func testDuplicateCharge() {
        let txns = [
            Fixture.txn("Chipotle", 14.20, Fixture.daysAgo(2)),
            Fixture.txn("Chipotle", 14.20, Fixture.daysAgo(2).addingTimeInterval(600)),
        ]
        let anomalies = AnomalyDetector().detect(in: txns, now: Fixture.now)
        XCTAssertEqual(anomalies.map(\.kind), [.duplicateCharge])
        XCTAssertEqual(anomalies.first?.transactionId, txns[1].id)
    }

    func testUnusuallyLargeVersusHistory() {
        var txns = (10...40).filter { $0 % 7 == 0 }.map { Fixture.txn("Shell", 45, Fixture.daysAgo($0)) }
        let spike = Fixture.txn("Shell", 180, Fixture.daysAgo(1))
        txns.append(spike)
        let anomalies = AnomalyDetector().detect(in: txns, now: Fixture.now)
        XCTAssertEqual(anomalies.count, 1)
        XCTAssertEqual(anomalies.first?.kind, .unusuallyLarge)
        XCTAssertEqual(anomalies.first?.transactionId, spike.id)
    }

    func testNewMerchantLargeCharge() {
        let txns = [Fixture.txn("Unknown Electronics Ltd", 899, Fixture.daysAgo(1))]
        XCTAssertEqual(AnomalyDetector().detect(in: txns, now: Fixture.now).first?.kind, .newMerchantLargeCharge)
    }

    func testOldAndNormalChargesAreQuiet() {
        let txns = [
            Fixture.txn("Unknown Electronics Ltd", 899, Fixture.daysAgo(90)),
            Fixture.txn("Starbucks", 6.5, Fixture.daysAgo(3)),
            Fixture.txn("Starbucks", 6.5, Fixture.daysAgo(5)),
            Fixture.txn("Paycheck", -2400, Fixture.daysAgo(1)),
        ]
        XCTAssertTrue(AnomalyDetector().detect(in: txns, now: Fixture.now).isEmpty)
    }
}
