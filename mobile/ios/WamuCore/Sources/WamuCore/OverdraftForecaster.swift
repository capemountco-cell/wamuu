import Foundation

public enum OverdraftRisk: String, Sendable, Comparable {
    case none
    case low
    case high
    case overdrawn

    private var rank: Int {
        switch self {
        case .none: return 0
        case .low: return 1
        case .high: return 2
        case .overdrawn: return 3
        }
    }

    public static func < (lhs: OverdraftRisk, rhs: OverdraftRisk) -> Bool { lhs.rank < rhs.rank }
}

/// A bill or paycheck the forecast expects inside its horizon.
public struct ForecastEvent: Equatable, Sendable {
    public var date: Date
    public var name: String
    /// Positive for money in, negative for money out.
    public var amount: Double

    public init(date: Date, name: String, amount: Double) {
        self.date = date
        self.name = name
        self.amount = amount
    }

    public var isIncome: Bool { amount > 0 }
}

public struct BalanceForecast: Equatable, Sendable {
    public var accountId: String
    public var accountName: String
    public var startingBalance: Double
    public var lowestBalance: Double
    public var lowestDate: Date
    /// First day the balance falls under the warning threshold, if any.
    public var firstBelowThreshold: Date?
    public var risk: OverdraftRisk
    /// Projected end-of-day balances for each day of the horizon.
    public var daily: [Double]
    /// Bills and paychecks that drive the projection, in date order.
    public var events: [ForecastEvent] = []
    /// Average everyday spending per day (excluding bills and transfers).
    public var dailySpend: Double = 0
}

/// Projects checking balances forward using upcoming recurring bills, recurring income and the average daily spend.
public struct OverdraftForecaster: Sendable {
    public var horizonDays: Int
    public var warningThreshold: Double
    public var calendar: Calendar

    public init(horizonDays: Int = 14, warningThreshold: Double = 100, calendar: Calendar = Calendar(identifier: .gregorian)) {
        self.horizonDays = horizonDays
        self.warningThreshold = warningThreshold
        self.calendar = calendar
    }

    public func forecast(accounts: [AccountSnapshot], transactions: [TransactionSnapshot], now: Date = Date()) -> [BalanceForecast] {
        let bills = SubscriptionDetector().detect(in: transactions, now: now)
        let income = RecurringIncomeDetector().detect(in: transactions, now: now)
        let billKeys = Set(bills.map(\.merchantKey))
        let start = calendar.startOfDay(for: now)

        return accounts.filter { $0.kind.isSpendingCash }.map { account in
            let dailySpend = averageDailySpend(accountId: account.id, transactions: transactions, excluding: billKeys, now: now)
            var balance = account.spendable
            var lowest = balance
            var lowestDate = start
            var firstBelow: Date? = balance < warningThreshold ? start : nil
            var daily: [Double] = []
            var events: [ForecastEvent] = []

            for offset in 1...max(horizonDays, 1) {
                guard let day = calendar.date(byAdding: .day, value: offset, to: start) else { continue }
                balance -= dailySpend
                for bill in bills where bill.accountId == account.id {
                    if occurs(bill.nextExpected, cadence: bill.cadence, on: day) {
                        balance -= bill.amount
                        events.append(ForecastEvent(date: day, name: bill.merchant, amount: -bill.amount))
                    }
                }
                for paycheck in income where paycheck.accountId == account.id {
                    if occurs(paycheck.nextExpected, cadence: paycheck.cadence, on: day) {
                        balance += paycheck.amount
                        events.append(ForecastEvent(date: day, name: paycheck.merchant, amount: paycheck.amount))
                    }
                }
                daily.append(balance)
                if balance < lowest {
                    lowest = balance
                    lowestDate = day
                }
                if firstBelow == nil, balance < warningThreshold {
                    firstBelow = day
                }
            }

            return BalanceForecast(
                accountId: account.id,
                accountName: account.name,
                startingBalance: account.spendable,
                lowestBalance: lowest,
                lowestDate: lowestDate,
                firstBelowThreshold: firstBelow,
                risk: risk(current: account.spendable, lowest: lowest),
                daily: daily,
                events: events,
                dailySpend: dailySpend
            )
        }
    }

    func risk(current: Double, lowest: Double) -> OverdraftRisk {
        if current < 0 { return .overdrawn }
        if lowest < 0 { return .high }
        if lowest < warningThreshold { return .low }
        return .none
    }

    /// True when a recurring event whose next date is `next` lands on `day` (handles several cycles inside the horizon).
    func occurs(_ next: Date, cadence: Cadence, on day: Date) -> Bool {
        var date = next
        let end = calendar.date(byAdding: .day, value: 1, to: day) ?? day
        var guardCount = 0
        while date < end && guardCount < 60 {
            if calendar.isDate(date, inSameDayAs: day) { return true }
            date = calendar.date(byAdding: SubscriptionDetector.component(for: cadence), value: SubscriptionDetector.step(for: cadence), to: date) ?? end
            guardCount += 1
        }
        return false
    }

    func averageDailySpend(accountId: String, transactions: [TransactionSnapshot], excluding billKeys: Set<String>, now: Date) -> Double {
        let windowDays = 30.0
        let cutoff = now.addingTimeInterval(-windowDays * 86_400)
        let spend = transactions
            .filter { $0.accountId == accountId && $0.isOutflow && $0.date >= cutoff && $0.date <= now }
            .filter { !billKeys.contains(MerchantNormalizer.key($0.merchant)) }
            .filter { $0.category != "Transfer" && $0.category != "Loan Payments" }
            .reduce(0) { $0 + $1.amount }
        return spend / windowDays
    }
}

/// Detects regular deposits such as paychecks.
public struct RecurringIncomeDetector: Sendable {
    public init() {}

    public func detect(in transactions: [TransactionSnapshot], now: Date = Date()) -> [DetectedSubscription] {
        // Re-use the subscription logic on mirrored inflows.
        let mirrored = transactions.filter(\.isInflow).map { txn -> TransactionSnapshot in
            var copy = txn
            copy.amount = -txn.amount
            return copy
        }
        return SubscriptionDetector(amountTolerance: 0.25).detect(in: mirrored, now: now)
            .filter { $0.cadence == .weekly || $0.cadence == .monthly }
    }
}
