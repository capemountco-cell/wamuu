import Foundation

public enum SmartAlertKind: String, Codable, Sendable, CaseIterable {
    case overdraftRisk
    case lowBalance
    case duplicateCharge
    case unusualCharge
    case newSubscription
    case priceIncrease
    case upcomingBill
    case deposit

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
        case .deposit: return 7
        }
    }
}

public struct SmartAlert: Equatable, Sendable, Identifiable {
    /// Stable key so the same alert is never raised twice.
    public var id: String
    /// Alerts sharing a group key describe the same real-world event (for example a pending deposit
    /// and the posted copy that replaces it), so only the first one should notify.
    public var groupKey: String?
    public var kind: SmartAlertKind
    public var title: String
    public var body: String
    public var transactionId: String?
    public var accountId: String?
    public var urgent: Bool
    /// When the thing the alert is about happened (a charge, a deposit). Nil for forecasts,
    /// which are about the future. Used to keep old history from sending notifications.
    public var eventDate: Date?

    public init(id: String, kind: SmartAlertKind, title: String, body: String, transactionId: String? = nil, accountId: String? = nil, urgent: Bool = false, groupKey: String? = nil, eventDate: Date? = nil) {
        self.id = id
        self.groupKey = groupKey
        self.kind = kind
        self.title = title
        self.body = body
        self.transactionId = transactionId
        self.accountId = accountId
        self.urgent = urgent
        self.eventDate = eventDate
    }

    /// Forecasts look ahead; everything else reports something that already happened.
    public var isForecast: Bool {
        kind == .overdraftRisk || kind == .lowBalance || kind == .upcomingBill
    }
}

public struct AlertPreferences: Equatable, Sendable {
    public var lowBalanceThreshold: Double
    /// Raise an alert for money coming in.
    public var depositsEnabled: Bool
    /// Deposits smaller than this are ignored. Zero means every deposit.
    public var depositMinimum: Double
    public var upcomingBillDays: Int
    /// Used to say whose account a deposit landed in.
    public var partnerName: String?

    public init(lowBalanceThreshold: Double = 100, depositsEnabled: Bool = true, depositMinimum: Double = 0,
                upcomingBillDays: Int = 3, partnerName: String? = nil) {
        self.lowBalanceThreshold = lowBalanceThreshold
        self.depositsEnabled = depositsEnabled
        self.depositMinimum = depositMinimum
        self.upcomingBillDays = upcomingBillDays
        self.partnerName = partnerName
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
                let firstNegative = forecast.daily.firstIndex { $0 < 0 }.flatMap { calendar.date(byAdding: .day, value: $0 + 1, to: calendar.startOfDay(for: now)) }
                let overdrawDay = firstNegative ?? forecast.lowestDate
                alerts.append(SmartAlert(id: "overdraft-\(forecast.accountId)-\(dayStamp)", kind: .overdraftRisk,
                                         title: "\(forecast.accountName) may overdraw on \(Self.exactDay(overdrawDay, calendar: calendar))",
                                         body: Self.overdraftBody(overdrawDay: overdrawDay, lowest: forecast.lowestBalance, lowestDate: forecast.lowestDate, now: now, calendar: calendar),
                                         accountId: forecast.accountId, urgent: true))
            case .low:
                if forecast.startingBalance < preferences.lowBalanceThreshold {
                    alerts.append(SmartAlert(id: "low-\(forecast.accountId)-\(dayStamp)", kind: .lowBalance,
                                             title: "\(forecast.accountName) is running low",
                                             body: "Only \(Money.format(forecast.startingBalance)) left to spend.",
                                             accountId: forecast.accountId))
                } else {
                    let when = "on " + Self.exactDay(forecast.lowestDate, calendar: calendar)
                    alerts.append(SmartAlert(id: "low-forecast-\(forecast.accountId)-\(dayStamp)", kind: .lowBalance,
                                             title: "\(forecast.accountName) will run low",
                                             body: "Projected to dip to \(Money.format(forecast.lowestBalance)) \(when).",
                                             accountId: forecast.accountId))
                }
            case .none:
                break
            }
        }

        let txnsById = Dictionary(transactions.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        for anomaly in AnomalyDetector().detect(in: transactions, now: now) {
            let txn = txnsById[anomaly.transactionId]
            let kind: SmartAlertKind = anomaly.kind == .duplicateCharge ? .duplicateCharge : .unusualCharge
            let title = anomaly.kind == .duplicateCharge ? "Possible double charge" : "Unusual charge"
            alerts.append(SmartAlert(id: "anomaly-\(anomaly.transactionId)", kind: kind, title: title,
                                     body: anomaly.reason, transactionId: anomaly.transactionId, accountId: txn?.accountId,
                                     urgent: anomaly.kind == .duplicateCharge, eventDate: txn?.date))
        }

        let subscriptions = SubscriptionDetector(calendar: calendar).detect(in: transactions, now: now)
        for sub in subscriptions {
            if sub.hasPriceIncrease, let previous = sub.previousAmount,
               now.timeIntervalSince(sub.lastCharged) <= 30 * 86_400 {
                alerts.append(SmartAlert(id: "price-\(sub.merchantKey)-\(Self.dayStamp(sub.lastCharged, calendar: calendar))", kind: .priceIncrease,
                                         title: "\(sub.merchant) went up",
                                         body: "Now \(Money.format(sub.amount)), was \(Money.format(previous)).",
                                         accountId: sub.accountId, eventDate: sub.lastCharged))
            }
            if sub.occurrences == 2, now.timeIntervalSince(sub.lastCharged) <= 10 * 86_400 {
                alerts.append(SmartAlert(id: "newsub-\(sub.merchantKey)", kind: .newSubscription,
                                         title: "New subscription: \(sub.merchant)",
                                         body: "\(Money.format(sub.amount)) \(sub.cadence.label.lowercased()). Still using it?",
                                         accountId: sub.accountId, eventDate: sub.lastCharged))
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

        if preferences.depositsEnabled {
            alerts.append(contentsOf: depositAlerts(accounts: accounts, transactions: transactions, now: now))
        }

        return alerts.sorted { lhs, rhs in
            if lhs.urgent != rhs.urgent { return lhs.urgent }
            if lhs.kind.priority != rhs.kind.priority { return lhs.kind.priority < rhs.kind.priority }
            return lhs.id < rhs.id
        }
    }

    /// Money arriving in a bank account: paychecks, refunds, payments from other people.
    /// Moves between the couple's own accounts and credit card payments are left out.
    func depositAlerts(accounts: [AccountSnapshot], transactions: [TransactionSnapshot], now: Date) -> [SmartAlert] {
        let accountsById = Dictionary(accounts.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let recentCutoff = calendar.startOfDay(for: now).addingTimeInterval(-2 * 86_400)
        let ignoredCategories: Set<String> = ["Transfer", "Loan Payments"]
        var alerts: [SmartAlert] = []
        for txn in transactions where txn.isInflow && txn.date >= recentCutoff && txn.date <= now.addingTimeInterval(86_400) {
            let amount = -txn.amount
            guard amount >= max(preferences.depositMinimum, 0.01), !ignoredCategories.contains(txn.category) else { continue }
            let account = accountsById[txn.accountId]
            let isRefund = Self.looksLikeRefund(txn)
            // A credit on a card is only worth a ping when it is a refund.
            if let account, account.kind == .credit || account.kind == .loan, !isRefund { continue }
            if let account, account.kind == .investment { continue }

            let source = MerchantNormalizer.displayName(txn.merchant)
            let title: String
            if isRefund {
                title = "\(Money.format(amount)) refund from \(source.replacingOccurrences(of: " Refund", with: ""))"
            } else if txn.category == "Income" {
                title = "Payday: \(Money.format(amount)) from \(source)"
            } else {
                title = "\(Money.format(amount)) deposit from \(source)"
            }

            var body = account.map { "Landed in \(owner(of: $0)) \($0.name)." } ?? "Money landed in your account."
            if txn.pending {
                body += " Pending, usually available within a day."
            } else if let account, account.kind == .checking || account.kind == .savings {
                body += " Available now: \(Money.format(account.spendable))."
            }

            let cents = Int((amount * 100).rounded())
            alerts.append(SmartAlert(id: "deposit-\(txn.id)", kind: .deposit, title: title, body: body,
                                     transactionId: txn.id, accountId: txn.accountId,
                                     groupKey: "deposit-\(txn.accountId)-\(MerchantNormalizer.key(txn.merchant))-\(cents)",
                                     eventDate: txn.date))
        }
        return alerts
    }

    private func owner(of account: AccountSnapshot) -> String {
        switch account.ownership {
        case .mine: return "your"
        case .joint: return "your joint"
        case .partner:
            if let name = preferences.partnerName?.split(separator: " ").first, !name.isEmpty {
                return "\(name)'s"
            }
            return "your partner's"
        }
    }

    static func looksLikeRefund(_ txn: TransactionSnapshot) -> Bool {
        let text = txn.merchant.lowercased()
        return text.contains("refund") || text.contains("return") || text.contains("reversal")
    }

    static func dayStamp(_ date: Date, calendar: Calendar) -> String {
        let comps = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d%02d%02d", comps.year ?? 0, comps.month ?? 0, comps.day ?? 0)
    }

    /// "Fri, Dec 12" in the calendar's time zone.
    static func exactDay(_ date: Date, calendar: Calendar) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "EEE, MMM d"
        return formatter.string(from: date)
    }

    /// "Upcoming bills could take it below zero tomorrow (Fri, Dec 4), down to -$216.20 by Thu, Dec 17."
    static func overdraftBody(overdrawDay: Date, lowest: Double, lowestDate: Date, now: Date, calendar: Calendar) -> String {
        let relative = relativeDay(overdrawDay, from: now, calendar: calendar)
        let start = relative.hasPrefix("in ") ? "on \(exactDay(overdrawDay, calendar: calendar))" : "\(relative) (\(exactDay(overdrawDay, calendar: calendar)))"
        if calendar.isDate(overdrawDay, inSameDayAs: lowestDate) {
            return "Upcoming bills could take it to \(Money.format(lowest)) \(start)."
        }
        return "Upcoming bills could take it below zero \(start), down to \(Money.format(lowest)) by \(exactDay(lowestDate, calendar: calendar))."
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
