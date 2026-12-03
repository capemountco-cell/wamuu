import Foundation

/// What the phone sends the server so an AI model can explain a balance forecast in plain words.
/// Only names, dates and amounts: no account numbers, bank logins or transaction IDs.
public struct ForecastBriefRequest: Codable, Equatable, Sendable {
    public struct Event: Codable, Equatable, Sendable {
        public var date: String
        public var name: String
        public var amount: Double

        public init(date: String, name: String, amount: Double) {
            self.date = date
            self.name = name
            self.amount = amount
        }
    }

    public struct CoverAccount: Codable, Equatable, Sendable {
        public var name: String
        public var owner: String
        public var available: Double

        public init(name: String, owner: String, available: Double) {
            self.name = name
            self.owner = owner
            self.available = available
        }
    }

    public var today: String
    public var accountName: String
    public var owner: String
    public var partnerName: String?
    public var risk: String
    public var availableNow: Double
    public var threshold: Double
    public var lowestBalance: Double
    public var lowestDate: String
    public var firstBelowThresholdDate: String?
    public var firstNegativeDate: String?
    public var dailySpend: Double
    public var events: [Event]
    public var coverAccounts: [CoverAccount]

    public init(today: String, accountName: String, owner: String, partnerName: String?, risk: String, availableNow: Double,
                threshold: Double, lowestBalance: Double, lowestDate: String, firstBelowThresholdDate: String?,
                firstNegativeDate: String?, dailySpend: Double, events: [Event], coverAccounts: [CoverAccount]) {
        self.today = today
        self.accountName = accountName
        self.owner = owner
        self.partnerName = partnerName
        self.risk = risk
        self.availableNow = availableNow
        self.threshold = threshold
        self.lowestBalance = lowestBalance
        self.lowestDate = lowestDate
        self.firstBelowThresholdDate = firstBelowThresholdDate
        self.firstNegativeDate = firstNegativeDate
        self.dailySpend = dailySpend
        self.events = events
        self.coverAccounts = coverAccounts
    }

    /// Builds the brief from an on-device forecast. Dates are computed here, never by the model.
    public static func make(forecast: BalanceForecast, account: AccountSnapshot, allAccounts: [AccountSnapshot],
                            threshold: Double, partnerName: String?, now: Date = Date(),
                            calendar: Calendar = Calendar(identifier: .gregorian)) -> ForecastBriefRequest {
        let start = calendar.startOfDay(for: now)
        var firstNegative: Date?
        for (offset, balance) in forecast.daily.enumerated() where balance < 0 {
            firstNegative = calendar.date(byAdding: .day, value: offset + 1, to: start)
            break
        }
        if forecast.startingBalance < 0 {
            firstNegative = start
        }
        let cover = allAccounts
            .filter { $0.id != account.id && ($0.kind == .checking || $0.kind == .savings) && $0.spendable > 0 }
            .sorted { $0.spendable > $1.spendable }
            .prefix(4)
            .map { CoverAccount(name: $0.name, owner: $0.ownership.rawValue, available: round2($0.spendable)) }
        return ForecastBriefRequest(
            today: WireDates.dayString(now),
            accountName: account.name,
            owner: account.ownership.rawValue,
            partnerName: partnerName,
            risk: forecast.risk.rawValue,
            availableNow: round2(forecast.startingBalance),
            threshold: round2(threshold),
            lowestBalance: round2(forecast.lowestBalance),
            lowestDate: WireDates.dayString(forecast.lowestDate),
            firstBelowThresholdDate: forecast.firstBelowThreshold.map(WireDates.dayString),
            firstNegativeDate: firstNegative.map(WireDates.dayString),
            dailySpend: round2(forecast.dailySpend),
            events: forecast.events.prefix(20).map { Event(date: WireDates.dayString($0.date), name: $0.name, amount: round2($0.amount)) },
            coverAccounts: Array(cover)
        )
    }

    static func round2(_ value: Double) -> Double { (value * 100).rounded() / 100 }
}

/// The server's plain-language take on a forecast.
public struct ForecastInsightDTO: Codable, Equatable, Sendable {
    public var headline: String
    public var body: String
    public var suggestion: String?

    public init(headline: String, body: String, suggestion: String? = nil) {
        self.headline = headline
        self.body = body
        self.suggestion = suggestion
    }

    /// Notification text: the explanation, then the suggested fix.
    public var notificationBody: String {
        guard let suggestion, !suggestion.isEmpty else { return body }
        return body + " " + suggestion
    }
}
