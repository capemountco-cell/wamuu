import Foundation

public enum Cadence: String, Codable, Sendable, CaseIterable {
    case weekly
    case monthly
    case quarterly
    case yearly

    public var days: Int {
        switch self {
        case .weekly: return 7
        case .monthly: return 30
        case .quarterly: return 91
        case .yearly: return 365
        }
    }

    public var label: String {
        switch self {
        case .weekly: return "Every week"
        case .monthly: return "Every month"
        case .quarterly: return "Every 3 months"
        case .yearly: return "Every year"
        }
    }

    /// Converts an amount charged at this cadence to a monthly cost.
    public func monthlyCost(of amount: Double) -> Double {
        amount * 30.0 / Double(days)
    }

    static func matching(intervalDays: Double) -> Cadence? {
        switch intervalDays {
        case 5...9: return .weekly
        case 26...35: return .monthly
        case 85...98: return .quarterly
        case 350...380: return .yearly
        default: return nil
        }
    }
}

/// A recurring charge detected from transaction history.
public struct DetectedSubscription: Equatable, Sendable, Identifiable {
    public var id: String { merchantKey }
    public var merchantKey: String
    public var merchant: String
    public var category: String
    public var amount: Double
    public var previousAmount: Double?
    public var cadence: Cadence
    public var lastCharged: Date
    public var nextExpected: Date
    public var occurrences: Int
    public var accountId: String

    /// True when the latest charge is noticeably higher than the one before it.
    public var hasPriceIncrease: Bool {
        guard let previousAmount else { return false }
        return amount - previousAmount >= 0.5 && amount > previousAmount * 1.03
    }

    public var monthlyCost: Double { cadence.monthlyCost(of: amount) }

    public init(merchantKey: String, merchant: String, category: String, amount: Double, previousAmount: Double?, cadence: Cadence,
                lastCharged: Date, nextExpected: Date, occurrences: Int, accountId: String) {
        self.merchantKey = merchantKey
        self.merchant = merchant
        self.category = category
        self.amount = amount
        self.previousAmount = previousAmount
        self.cadence = cadence
        self.lastCharged = lastCharged
        self.nextExpected = nextExpected
        self.occurrences = occurrences
        self.accountId = accountId
    }
}

public struct SubscriptionDetector: Sendable {
    /// Allowed relative difference between charges of the same subscription.
    public var amountTolerance: Double
    public var calendar: Calendar

    public init(amountTolerance: Double = 0.2, calendar: Calendar = Calendar(identifier: .gregorian)) {
        self.amountTolerance = amountTolerance
        self.calendar = calendar
    }

    public func detect(in transactions: [TransactionSnapshot], now: Date = Date()) -> [DetectedSubscription] {
        let outflows = transactions.filter { $0.isOutflow && !$0.pending }
        let groups = Dictionary(grouping: outflows) { MerchantNormalizer.key($0.merchant) }
        var result: [DetectedSubscription] = []

        for (key, group) in groups where group.count >= 2 {
            let sorted = group.sorted { $0.date < $1.date }
            guard let latest = sorted.last else { continue }
            // Keep only charges whose amount is close to the latest one; one-off purchases at the same merchant are ignored.
            let similar = sorted.filter { abs($0.amount - latest.amount) <= max(latest.amount * amountTolerance, 1.0) }
            guard similar.count >= 2 else { continue }

            let intervals = zip(similar.dropFirst(), similar).map { later, earlier in
                later.date.timeIntervalSince(earlier.date) / 86_400
            }
            guard let medianInterval = Self.median(intervals), let cadence = Cadence.matching(intervalDays: medianInterval) else {
                continue
            }
            // Every gap should look like the same cadence, otherwise it is just a frequently visited shop.
            let consistent = intervals.allSatisfy { Cadence.matching(intervalDays: $0) == cadence }
            guard consistent else { continue }
            // Stale: no charge for more than two cycles means it was likely cancelled.
            let daysSinceLast = now.timeIntervalSince(latest.date) / 86_400
            guard daysSinceLast <= Double(cadence.days) * 2 + 3 else { continue }

            let next = calendar.date(byAdding: Self.component(for: cadence), value: Self.step(for: cadence), to: latest.date) ?? latest.date
            let previous = similar.count >= 2 ? similar[similar.count - 2].amount : nil
            result.append(DetectedSubscription(
                merchantKey: key,
                merchant: MerchantNormalizer.displayName(latest.merchant),
                category: latest.category,
                amount: latest.amount,
                previousAmount: previous,
                cadence: cadence,
                lastCharged: latest.date,
                nextExpected: next,
                occurrences: similar.count,
                accountId: latest.accountId
            ))
        }
        return result.sorted { $0.nextExpected < $1.nextExpected }
    }

    static func component(for cadence: Cadence) -> Calendar.Component {
        switch cadence {
        case .weekly: return .day
        case .monthly, .quarterly: return .month
        case .yearly: return .year
        }
    }

    static func step(for cadence: Cadence) -> Int {
        switch cadence {
        case .weekly: return 7
        case .monthly: return 1
        case .quarterly: return 3
        case .yearly: return 1
        }
    }

    static func median(_ values: [Double]) -> Double? {
        guard !values.isEmpty else { return nil }
        let sorted = values.sorted()
        let mid = sorted.count / 2
        return sorted.count % 2 == 0 ? (sorted[mid - 1] + sorted[mid]) / 2 : sorted[mid]
    }
}
