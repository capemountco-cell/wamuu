import Foundation

public enum AnomalyKind: String, Codable, Sendable {
    case duplicateCharge
    case unusuallyLarge
    case newMerchantLargeCharge
    case priceIncrease
}

public struct Anomaly: Equatable, Sendable {
    public var kind: AnomalyKind
    public var transactionId: String
    public var reason: String

    public init(kind: AnomalyKind, transactionId: String, reason: String) {
        self.kind = kind
        self.transactionId = transactionId
        self.reason = reason
    }
}

/// Flags "strange" charges: duplicates, amounts far above a merchant's normal, and large first-time charges.
public struct AnomalyDetector: Sendable {
    public var duplicateWindow: TimeInterval
    public var largeMultiplier: Double
    public var newMerchantThreshold: Double
    public var recentWindowDays: Double

    public init(duplicateWindow: TimeInterval = 86_400, largeMultiplier: Double = 2.5, newMerchantThreshold: Double = 250, recentWindowDays: Double = 30) {
        self.duplicateWindow = duplicateWindow
        self.largeMultiplier = largeMultiplier
        self.newMerchantThreshold = newMerchantThreshold
        self.recentWindowDays = recentWindowDays
    }

    public func detect(in transactions: [TransactionSnapshot], now: Date = Date()) -> [Anomaly] {
        let outflows = transactions.filter(\.isOutflow).sorted { $0.date < $1.date }
        let recentCutoff = now.addingTimeInterval(-recentWindowDays * 86_400)
        var anomalies: [Anomaly] = []
        var flagged: Set<String> = []
        var history: [String: [Double]] = [:]
        var lastByKey: [String: TransactionSnapshot] = [:]

        for txn in outflows {
            let key = MerchantNormalizer.key(txn.merchant)
            let isRecent = txn.date >= recentCutoff
            let name = MerchantNormalizer.displayName(txn.merchant)

            if isRecent, let previous = lastByKey[key],
               previous.accountId == txn.accountId,
               abs(previous.amount - txn.amount) < 0.01,
               txn.date.timeIntervalSince(previous.date) <= duplicateWindow,
               previous.id != txn.id {
                anomalies.append(Anomaly(kind: .duplicateCharge, transactionId: txn.id,
                                         reason: "\(name) charged \(Money.format(txn.amount)) twice in a short time"))
                flagged.insert(txn.id)
            }

            let past = history[key] ?? []
            // Money sent to people (Zelle, Venmo) and loan payments vary by design; size alone means nothing.
            let sizeMatters = !Self.variableCategories.contains(txn.category)
            if isRecent, sizeMatters, !flagged.contains(txn.id) {
                if past.count >= 3, let median = SubscriptionDetector.median(past), median > 0,
                   txn.amount >= median * largeMultiplier, txn.amount - median >= 20 {
                    anomalies.append(Anomaly(kind: .unusuallyLarge, transactionId: txn.id,
                                             reason: "\(Money.format(txn.amount)) at \(name) is much higher than your usual \(Money.format(median))"))
                    flagged.insert(txn.id)
                } else if past.isEmpty, txn.amount >= newMerchantThreshold {
                    anomalies.append(Anomaly(kind: .newMerchantLargeCharge, transactionId: txn.id,
                                             reason: "First charge from \(name), for \(Money.format(txn.amount))"))
                    flagged.insert(txn.id)
                }
            }
            history[key, default: []].append(txn.amount)
            lastByKey[key] = txn
        }
        return anomalies
    }

    static let variableCategories: Set<String> = ["Transfer", "Loan Payments"]
}
