import Foundation

public struct CategoryTotal: Equatable, Sendable, Identifiable {
    public var id: String { category }
    public var category: String
    public var total: Double
    public var count: Int
}

public struct MonthSummary: Equatable, Sendable {
    public var moneyIn: Double
    public var moneyOut: Double
    public var byCategory: [CategoryTotal]
    public var byOwnership: [Ownership: Double]

    public var net: Double { moneyIn - moneyOut }
}

public enum SpendingSummary {
    /// Totals for the calendar month containing `month`. Transfers between own accounts are excluded.
    public static func month(containing month: Date, transactions: [TransactionSnapshot], ownershipByAccount: [String: Ownership], calendar: Calendar = Calendar(identifier: .gregorian)) -> MonthSummary {
        guard let interval = calendar.dateInterval(of: .month, for: month) else {
            return MonthSummary(moneyIn: 0, moneyOut: 0, byCategory: [], byOwnership: [:])
        }
        let inMonth = transactions.filter { interval.contains($0.date) && $0.category != "Transfer" }
        var moneyIn = 0.0
        var moneyOut = 0.0
        var categories: [String: (Double, Int)] = [:]
        var owners: [Ownership: Double] = [:]
        for txn in inMonth {
            if txn.isInflow {
                moneyIn += -txn.amount
            } else {
                moneyOut += txn.amount
                let current = categories[txn.category] ?? (0, 0)
                categories[txn.category] = (current.0 + txn.amount, current.1 + 1)
                let owner = ownershipByAccount[txn.accountId] ?? .joint
                owners[owner, default: 0] += txn.amount
            }
        }
        let byCategory = categories
            .map { CategoryTotal(category: $0.key, total: $0.value.0, count: $0.value.1) }
            .sorted { $0.total > $1.total }
        return MonthSummary(moneyIn: moneyIn, moneyOut: moneyOut, byCategory: byCategory, byOwnership: owners)
    }
}
