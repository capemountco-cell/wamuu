import XCTest
@testable import WamuCore

final class ForecastAndAlertTests: XCTestCase {
    private func rentHistory(account: String = "chk") -> [TransactionSnapshot] {
        [
            Fixture.txn("Rent Payment Oakwood", 1200, Fixture.date(2026, 1, 22), account: account, category: "Housing"),
            Fixture.txn("Rent Payment Oakwood", 1200, Fixture.date(2026, 2, 22), account: account, category: "Housing"),
        ]
    }

    func testPredictsOverdraftFromUpcomingBill() {
        let account = AccountSnapshot(id: "chk", name: "Joint Checking", kind: .checking, currentBalance: 900, ownership: .joint)
        let forecasts = OverdraftForecaster(horizonDays: 14, warningThreshold: 100, calendar: Fixture.calendar)
            .forecast(accounts: [account], transactions: rentHistory(), now: Fixture.now)
        XCTAssertEqual(forecasts.count, 1)
        let forecast = forecasts[0]
        XCTAssertEqual(forecast.risk, .high)
        XCTAssertEqual(forecast.lowestBalance, -300, accuracy: 0.01)
        XCTAssertEqual(forecast.lowestDate, Fixture.calendar.startOfDay(for: Fixture.date(2026, 3, 22)))
        XCTAssertEqual(forecast.daily.count, 14)
    }

    func testIncomeOffsetsBills() {
        var txns = rentHistory()
        txns += [
            Fixture.txn("ACME PAYROLL", -1500, Fixture.date(2026, 1, 21), category: "Income"),
            Fixture.txn("ACME PAYROLL", -1500, Fixture.date(2026, 2, 21), category: "Income"),
        ]
        let account = AccountSnapshot(id: "chk", name: "Checking", kind: .checking, currentBalance: 900, ownership: .mine)
        let forecast = OverdraftForecaster(calendar: Fixture.calendar).forecast(accounts: [account], transactions: txns, now: Fixture.now)[0]
        XCTAssertEqual(forecast.risk, .none)
    }

    func testSavingsAreNotForecast() {
        let savings = AccountSnapshot(id: "sav", name: "Savings", kind: .savings, currentBalance: 5, ownership: .joint)
        XCTAssertTrue(OverdraftForecaster().forecast(accounts: [savings], transactions: [], now: Fixture.now).isEmpty)
    }

    func testAlertEngineRaisesUrgentOverdraftFirst() {
        let account = AccountSnapshot(id: "chk", name: "Joint Checking", kind: .checking, currentBalance: 900, ownership: .joint)
        var txns = rentHistory()
        txns.append(Fixture.txn("Chipotle", 14.2, Fixture.daysAgo(1)))
        txns.append(Fixture.txn("Chipotle", 14.2, Fixture.daysAgo(1).addingTimeInterval(60)))
        let alerts = AlertEngine(calendar: Fixture.calendar).evaluate(accounts: [account], transactions: txns, now: Fixture.now)
        XCTAssertEqual(alerts.first?.kind, .overdraftRisk)
        XCTAssertTrue(alerts.contains { $0.kind == .duplicateCharge })
        XCTAssertTrue(alerts.contains { $0.kind == .upcomingBill && $0.title.contains("in 2 days") })
        XCTAssertEqual(Set(alerts.map(\.id)).count, alerts.count, "alert ids must be unique")
    }

    func testOverdrawnAccount() {
        let account = AccountSnapshot(id: "chk", name: "Checking", kind: .checking, currentBalance: -42, ownership: .mine)
        let alerts = AlertEngine(calendar: Fixture.calendar).evaluate(accounts: [account], transactions: [], now: Fixture.now)
        XCTAssertEqual(alerts.first?.title, "Checking is overdrawn")
        XCTAssertEqual(alerts.first?.urgent, true)
    }

    func testMonthSummaryExcludesTransfers() {
        let txns = [
            Fixture.txn("Whole Foods", 120, Fixture.date(2026, 3, 3), account: "a", category: "Groceries"),
            Fixture.txn("Chipotle", 30, Fixture.date(2026, 3, 4), account: "b", category: "Dining"),
            Fixture.txn("Payroll", -2000, Fixture.date(2026, 3, 1), account: "a", category: "Income"),
            Fixture.txn("Transfer to savings", 500, Fixture.date(2026, 3, 2), account: "a", category: "Transfer"),
            Fixture.txn("Whole Foods", 99, Fixture.date(2026, 2, 27), account: "a", category: "Groceries"),
        ]
        let summary = SpendingSummary.month(containing: Fixture.now, transactions: txns, ownershipByAccount: ["a": .mine, "b": .partner], calendar: Fixture.calendar)
        XCTAssertEqual(summary.moneyIn, 2000)
        XCTAssertEqual(summary.moneyOut, 150)
        XCTAssertEqual(summary.net, 1850)
        XCTAssertEqual(summary.byCategory.first?.category, "Groceries")
        XCTAssertEqual(summary.byOwnership[.partner], 30)
    }

    func testMoneyFormatting() {
        XCTAssertEqual(Money.format(1234.5), "$1,234.50")
        XCTAssertEqual(Money.formatSigned(transactionAmount: -50), "+$50.00")
        XCTAssertEqual(Money.formatSigned(transactionAmount: 9.99), "-$9.99")
    }

    func testPlaidMappings() {
        XCTAssertEqual(Categories.fromPlaid(primary: "FOOD_AND_DRINK", detailed: "FOOD_AND_DRINK_GROCERIES"), "Groceries")
        XCTAssertEqual(Categories.fromPlaid(primary: "RENT_AND_UTILITIES", detailed: "RENT_AND_UTILITIES_RENT"), "Housing")
        XCTAssertEqual(AccountKind.fromPlaid(type: "depository", subtype: "savings"), .savings)
        XCTAssertEqual(AccountKind.fromPlaid(type: "credit", subtype: "credit card"), .credit)
    }

    func testWireDayParsing() {
        let date = WireDates.day("2026-03-05")
        XCTAssertNotNil(date)
        XCTAssertEqual(WireDates.dayString(date!), "2026-03-05")
        XCTAssertNotNil(WireDates.timestamp("2026-03-05T10:15:30.123Z"))
        XCTAssertNotNil(WireDates.timestamp("2026-03-05T10:15:30Z"))
        let micro = WireDates.timestamp("2026-12-03T05:45:10.356981+00:00")
        XCTAssertNotNil(micro)
        XCTAssertEqual(micro?.timeIntervalSince1970 ?? 0, 1_796_276_710.356, accuracy: 0.01)
    }
}

final class ForecastBriefTests: XCTestCase {
    func testBriefCarriesExactDatesEventsAndCoverAccounts() {
        let checking = AccountSnapshot(id: "chk", name: "Joint Checking", kind: .checking, currentBalance: 600, ownership: .joint)
        let savings = AccountSnapshot(id: "sav", name: "Rainy Day", kind: .savings, currentBalance: 4000, ownership: .mine)
        var txns: [TransactionSnapshot] = []
        for month in 1...4 {
            let date = Fixture.calendar.date(byAdding: .month, value: -month, to: Fixture.date(2026, 3, 25))!
            txns.append(Fixture.txn("Greenway Apartments", 1800, date, account: "chk", category: "Housing"))
        }
        let forecaster = OverdraftForecaster(horizonDays: 14, warningThreshold: 100, calendar: Fixture.calendar)
        guard let forecast = forecaster.forecast(accounts: [checking, savings], transactions: txns, now: Fixture.now).first else {
            return XCTFail("no forecast")
        }
        XCTAssertEqual(forecast.risk, .high)
        XCTAssertEqual(forecast.events.first?.amount, -1800)

        let brief = ForecastBriefRequest.make(forecast: forecast, account: checking, allAccounts: [checking, savings],
                                              threshold: 100, partnerName: "Sam", now: Fixture.now, calendar: Fixture.calendar)
        XCTAssertEqual(brief.availableNow, 600)
        XCTAssertEqual(brief.events.first?.name, "Greenway Apartments")
        XCTAssertNotNil(brief.firstNegativeDate)
        XCTAssertEqual(brief.coverAccounts.map(\.name), ["Rainy Day"])

        let alert = AlertEngine(calendar: Fixture.calendar).evaluate(accounts: [checking, savings], transactions: txns, now: Fixture.now)
            .first { $0.kind == .overdraftRisk }
        XCTAssertNotNil(alert)
        XCTAssertTrue(alert?.title.contains("may overdraw on ") ?? false, alert?.title ?? "")
    }
}
