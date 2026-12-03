import Foundation

public enum SmartAlertKind: String, Codable, Sendable, CaseIterable {
    case overdraftRisk
    case lowBalance
    case duplicateCharge
    case unusualCharge
    case newSubscription
    case priceIncrease
    case upcomingBill
    case largeDeposit

    /// Lower numbers are shown first.
    public var priority: Int {
        switch self {
        case .overdraftRisk: return 0
        case .lowBalance: return 1
        case .duplicateCharge: return 2
        case .unusualCharge: return 3
        case .upcomingBill: return 4
        case .priceIncrease: return 5
        case .newSubscription: return 6
        case .largeDeposit: return 7
        }
    }
}

public struct SmartAlert: Equatable, Sendable, Identifiable {
    /// Stable key so the same alert is never raised twice.
    public var id: String
    public var kind: SmartAlertKind
    public var title: String
    public var body: String
    public var transactionId: String?
    public var accountId: String?
    public var urgent: Bool

    public init(id: String, kind: SmartAlertKind, title: String, body: String, transactionId: String? = nil, accountId: String? = nil, urgent: Bool = false) {
        self.id = id
        self.kind = kind
        self.title = title
        self.body = body
        self.transactionId = transactionId
        self.accountId = accountId
        self.urgent = urgent
    }
}

public struct AlertPreferences: Equatable, Sendable {
    public var lowBalanceThreshold: Double
    public var largeDepositThreshold: Double
    public var upcomingBillDays: Int

    public init(lowBalanceThreshold: Double = 100, largeDepositThreshold: Double = 500, upcomingBillDays: Int = 3) {
        self.lowBalanceThreshold = lowBalanceThreshold
        self.largeDepositThreshold = largeDepositThreshold
        self.upcomingBillDays = upcomingBillDays
    }
}

/// Combines forecasting, subscription and anomaly detection into a list of alerts for the couple.
public struct AlertEngine: Sendable {
    public var preferences: AlertPreferences
    public var calendar: Calendar

    public init(preferences: AlertPreferences = AlertPreferences(), calendar: Calendar = Calendar(identifier: .gregorian)) {
        self.preferences = preferences
        self.calendar = calendar
    }

    public func evaluate(accounts: [AccountSnapshot], transactions: [TransactionSnapshot], now: Date = Date()) -> [SmartAlert] {
        var alerts: [SmartAlert] = []
        let dayStamp = Self.dayStamp(now, calendar: calendar)

        let forecaster = OverdraftForecaster(horizonDays: 14, warningThreshold: preferences.lowBalanceThreshold, calendar: calendar)
        for forecast in forecaster.forecast(accounts: accounts, transactions: transactions, now: now) {
            switch forecast.risk {
            case .overdrawn:
                alerts.append(SmartAlert(id: "overdrawn-\(forecast.accountId)-\(dayStamp)", kind: .overdraftRisk,
                                         title: "\(forecast.accountName) is overdrawn",
                                         body: "Balance is \(Money.format(forecast.startingBalance)). Move money in to avoid fees.",
                                         accountId: forecast.accountId, urgent: true))
            case .high:
                let when = Self.relativeDay(forecast.lowestDate, from: now, calendar: calendar)
                alerts.append(SmartAlert(id: "overdraft-\(forecast.accountId)-\(dayStamp)", kind: .overdraftRisk,
                                         title: "Heads up: \(forecast.accountName) may overdraw",
                                         body: "Upcoming bills could take it to \(Money.format(forecast.lowestBalance)) \(when).",
                                         accountId: forecast.accountId, urgent: true))
            case .low:
                if forecast.startingBalance < preferences.lowBalanceThreshold {
                    alerts.append(SmartAlert(id: "low-\(forecast.accountId)-\(dayStamp)", kind: .lowBalance,
                                             title: "\(forecast.accountName) is running low",
                                             body: "Only \(Money.format(forecast.startingBalance)) left to spend.",
                                             accountId: forecast.accountId))
                } else {
                    let when = Self.relativeDay(forecast.lowestDate, from: now, calendar: calendar)
                    alerts.append(SmartAlert(id: "low-forecast-\(forecast.accountId)-\(dayStamp)", kind: .lowBalance,
                                             title: "\(forecast.accountName) will run low",
                                             body: "Projected to dip to \(Money.format(forecast.lowestBalance)) \(when).",
                                             accountId: forecast.accountId))
                }
            case .none:
                break
            }
        }

        for anomaly in AnomalyDetector().detect(in: transactions, now: now) {
            let kind: SmartAlertKind = anomaly.kind == .duplicateCharge ? .duplicateCharge : .unusualCharge
            let title = anomaly.kind == .duplicateCharge ? "Possible double charge" : "Unusual charge"
            alerts.append(SmartAlert(id: "anomaly-\(anomaly.transactionId)", kind: kind, title: title,
                                     body: anomaly.reason, transactionId: anomaly.transactionId, urgent: anomaly.kind == .duplicateCharge))
        }

        let subscriptions = SubscriptionDetector(calendar: calendar).detect(in: transactions, now: now)
        for sub in subscriptions {
            if sub.hasPriceIncrease, let previous = sub.previousAmount,
               now.timeIntervalSince(sub.lastCharged) <= 30 * 86_400 {
                alerts.append(SmartAlert(id: "price-\(sub.merchantKey)-\(Self.dayStamp(sub.lastCharged, calendar: calendar))", kind: .priceIncrease,
                                         title: "\(sub.merchant) went up",
                                         body: "Now \(Money.format(sub.amount)), was \(Money.format(previous)).",
                                         accountId: sub.accountId))
            }
            if sub.occurrences == 2, now.timeIntervalSince(sub.lastCharged) <= 10 * 86_400 {
                alerts.append(SmartAlert(id: "newsub-\(sub.merchantKey)", kind: .newSubscription,
                                         title: "New subscription: \(sub.merchant)",
                                         body: "\(Money.format(sub.amount)) \(sub.cadence.label.lowercased()). Still using it?",
                                         accountId: sub.accountId))
            }
            let daysUntil = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: sub.nextExpected)).day ?? 99
            if daysUntil >= 0, daysUntil <= preferences.upcomingBillDays {
                let when = Self.relativeDay(sub.nextExpected, from: now, calendar: calendar)
                alerts.append(SmartAlert(id: "bill-\(sub.merchantKey)-\(Self.dayStamp(sub.nextExpected, calendar: calendar))", kind: .upcomingBill,
                                         title: "\(sub.merchant) is due \(when)",
                                         body: "\(Money.format(sub.amount)) will be charged.",
                                         accountId: sub.accountId))
            }
        }

        let recentCutoff = now.addingTimeInterval(-3 * 86_400)
        for txn in transactions where txn.isInflow && -txn.amount >= preferences.largeDepositThreshold && txn.date >= recentCutoff {
            alerts.append(SmartAlert(id: "deposit-\(txn.id)", kind: .largeDeposit,
                                     title: "\(Money.format(-txn.amount)) came in",
                                     body: "\(MerchantNormalizer.displayName(txn.merchant)) deposit landed.",
                                     transactionId: txn.id, accountId: txn.accountId))
        }

        return alerts.sorted { lhs, rhs in
            if lhs.urgent != rhs.urgent { return lhs.urgent }
            if lhs.kind.priority != rhs.kind.priority { return lhs.kind.priority < rhs.kind.priority }
            return lhs.id < rhs.id
        }
    }

    static func dayStamp(_ date: Date, calendar: Calendar) -> String {
        let comps = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d%02d%02d", comps.year ?? 0, comps.month ?? 0, comps.day ?? 0)
    }

    static func relativeDay(_ date: Date, from now: Date, calendar: Calendar) -> String {
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: date)).day ?? 0
        switch days {
        case ..<1: return "today"
        case 1: return "tomorrow"
        default: return "in \(days) days"
        }
    }
}
